/// Decodes scroll events from the two mouse encodings Whisker asks for.
/// Other mouse events are recognised and dropped.
enum MouseReport {
    /// xterm's SGR encoding (mode 1006), `CSI < button ; x ; y M`.
    ///
    /// Terminals send one report per row of travel, having already applied the
    /// user's scroll multiplier, so each report counts as a single row.
    static func sgr(_ parameters: Substring) -> MouseEvent? {
        let values = parameters.split(separator: ";", omittingEmptySubsequences: false).map(number)
        guard values.count == 3, let button = values[0], let x = values[1], let y = values[2] else { return nil }
        let modifierBits = button & 0b11100
        let rows: Double
        switch button & ~0b11100 {
        case 64: rows = -1
        case 65: rows = 1
        default: return nil
        }
        var modifiers: KeyModifiers = []
        if modifierBits & 4 != 0 { modifiers.insert(.shift) }
        if modifierBits & 8 != 0 { modifiers.insert(.alt) }
        if modifierBits & 16 != 0 { modifiers.insert(.control) }
        return MouseEvent(
            kind: .scroll(.init(amount: .rows(rows), phase: .none)),
            position: Position(x: x - 1, y: y - 1),
            modifiers: modifiers
        )
    }

    /// kitty's detailed encoding (mode 5523), `CSI > type:serial ; x ; y ; ... M`.
    /// https://sw.kovidgoyal.net/kitty/misc-protocol/#detailed-mouse-events
    static func detailed(_ parameters: Substring) -> MouseEvent? {
        let fields = parameters.split(separator: ";", omittingEmptySubsequences: false).map {
            $0.split(separator: ":", omittingEmptySubsequences: false).map(number)
        }
        guard fields.count >= 14, fields[0][0] == 4,
              let x = fields[1][0], let y = fields[2][0],
              let modifierField = fields[6][0],
              let magnitude = fields[9][0], let sign = fields[9].count > 1 ? fields[9][1] : 0,
              let unit = fields[10][0], let phaseField = fields[12][0], let flags = fields[13][0]
        else { return nil }

        let distance = Double(sign == 1 ? -magnitude : magnitude)
        var multiplier: Double?
        if fields[10].count > 1 {
            guard let thousandths = fields[10][1] else { return nil }
            multiplier = Double(thousandths) / 1000
        }
        let amount: MouseEvent.ScrollDelta.Amount
        switch unit {
        case 1: amount = .rows(distance / 120 * (multiplier ?? 3))
        case 2: amount = .pixels(distance * (multiplier ?? 1))
        default: return nil
        }

        let isMomentum = flags & 1 != 0
        let phase: MouseEvent.ScrollDelta.Phase
        switch phaseField {
        case 0: phase = .none
        case 1, 5: phase = isMomentum ? .continued : .began
        default: phase = .continued
        }

        return MouseEvent(
            kind: .scroll(.init(amount: amount, phase: phase)),
            position: Position(x: x - 1, y: y - 1),
            modifiers: detailedModifiers(modifierField)
        )
    }

    /// A parameter, zero when left out. Rejects values too large to do arithmetic on.
    private static func number(_ text: Substring) -> Int? {
        text.isEmpty ? 0 : Int32(text).map(Int.init)
    }

    /// kitty sends one plus a bit field.
    private static func detailedModifiers(_ field: Int) -> KeyModifiers {
        let bits = max(0, field - 1)
        var modifiers: KeyModifiers = []
        if bits & 1 != 0 { modifiers.insert(.shift) }
        if bits & 2 != 0 { modifiers.insert(.alt) }
        if bits & 4 != 0 { modifiers.insert(.control) }
        if bits & 32 != 0 { modifiers.insert(.meta) }
        return modifiers
    }
}
