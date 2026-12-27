/// A rectangle of the frame that the terminal can scroll by pixels.
struct ScrollRegion {
    var rect: Rect
    /// Pixels from the top of the content to the top of the rectangle.
    var position: Int
    var cellHeight: Int
    /// The row above the rectangle, partly visible while the position is between rows.
    var partialRow: [Int: Cell] = [:]
    /// The commands in the frame that draw this region's own content.
    var commands: Range<Int> = 0..<0

    /// The content row drawn in the rectangle's first row.
    var firstRow: Int { (position + cellHeight - 1) / cellHeight }
}

/// Keeps the terminal's smooth scroll regions in step with the frame, using
/// kitty's smooth scrolling protocol.
/// https://github.com/kovidgoyal/kitty/blob/master/docs/smooth-scrolling-protocol.rst
///
/// The terminal moves the cells itself, so every scroll also moves the cells the
/// renderer believes are on screen. Rows entering the region are marked unknown,
/// which makes the ordinary diff draw them in full.
///
/// Regions always rest with the partly visible row above the rectangle. The
/// terminal does that when it scrolls forward. To scroll backward, the renderer
/// scrolls past the target to a whole row, draws that row, then scrolls forward.
struct ScrollRegionRenderer {
    /// Never equal to a drawable cell, so the diff always replaces it.
    static let unknown = Cell(char: "\0")

    fileprivate struct Active {
        let id: Int
        let rect: Rect
        let cellHeight: Int
        var position: Int
        var firstRow: Int
        /// The row the terminal keeps above the rectangle, or `nil` if unsure.
        var keptRow: [Int: Cell]?
    }

    private var active: [Active] = []

    /// Bring the terminal's regions to the frame's positions, updating `screen`
    /// to match. The caller must have opened a
    /// synchronized update and must draw the rest of the frame inside it.
    mutating func update(
        _ regions: [ScrollRegion],
        screen: inout [Position: Cell],
        backend: TerminalBackend
    ) {
        for region in regions {
            guard let index = active.firstIndex(where: { $0.matches(region) }) else { continue }
            scroll(&active[index], to: region, screen: &screen, backend: backend)
        }
    }

    func needsUpdate(_ regions: [ScrollRegion]) -> Bool {
        active.count != regions.count || regions.contains { region in
            guard let current = active.first(where: { $0.matches(region) }) else { return true }
            return current.position != region.position || !current.shows(region)
        }
    }

    /// Remove regions that left the frame and define the new ones.
    mutating func reconcile(_ regions: [ScrollRegion], backend: TerminalBackend) {
        // Removals go first, because a new region can't overlap an old one.
        active.removeAll { current in
            guard !regions.contains(where: current.matches) else { return false }
            backend.writeRaw("\u{1b}]2254;a=r:i=\(current.id)\u{1b}\\")
            return true
        }
        for region in regions where !active.contains(where: { $0.matches(region) }) {
            let id = (1...).first { id in !active.contains { $0.id == id } } ?? 1
            // A region starts on a whole row.
            let row = region.position / region.cellHeight
            let rect = region.rect
            backend.writeRaw(
                "\u{1b}]2254;a=d:i=\(id):x=\(rect.x + 1):y=\(rect.y + 1):w=\(rect.width):h=\(rect.height)"
                    + ":P=\(row * region.cellHeight)\u{1b}\\")
            active.append(Active(
                id: id, rect: rect, cellHeight: region.cellHeight,
                position: row * region.cellHeight, firstRow: row, keptRow: nil))
        }
    }

    mutating func removeAll(backend: TerminalBackend) {
        guard !active.isEmpty else { return }
        backend.writeRaw("\u{1b}]2254;a=r\u{1b}\\")
        active.removeAll()
    }

    private func scroll(
        _ current: inout Active,
        to region: ScrollRegion,
        screen: inout [Position: Cell],
        backend: TerminalBackend
    ) {
        let isAligned = region.position.isMultiple(of: region.cellHeight)
        if !isAligned, region.position < current.position || current.keptRow(for: region, on: screen) != region.partialRow {
            let row = region.firstRow - 1
            move(&current, to: row * region.cellHeight, firstRow: row, screen: &screen, backend: backend)
            draw(region.partialRow, in: region.rect, screen: &screen, backend: backend)
        }
        if region.position != current.position {
            move(&current, to: region.position, firstRow: region.firstRow, screen: &screen, backend: backend)
        }
    }

    private func move(
        _ current: inout Active,
        to position: Int,
        firstRow: Int,
        screen: inout [Position: Cell],
        backend: TerminalBackend
    ) {
        backend.writeRaw("\u{1b}]2254;a=s:i=\(current.id):P=\(position)\u{1b}\\")
        let rows = firstRow - current.firstRow
        if rows != 0 {
            current.keptRow = rows > 0 ? current.row(rows - 1, on: screen) : nil
            shift(current.rect, by: rows, screen: &screen)
        }
        current.position = position
        current.firstRow = firstRow
    }

    private func draw(
        _ row: [Int: Cell], in rect: Rect, screen: inout [Position: Cell], backend: TerminalBackend
    ) {
        // Blanks first, so none lands on the right half of a wide glyph.
        let columns = rect.minX..<rect.maxX
        backend.write(columns.filter { row[$0] == nil }.map {
            RenderCommand(position: Position(x: $0, y: rect.y), cell: .empty)
        })
        backend.write(row.map { RenderCommand(position: Position(x: $0.key, y: rect.y), cell: $0.value) })
        for x in columns { screen[Position(x: x, y: rect.y)] = row[x] }
    }

    private func shift(_ rect: Rect, by rows: Int, screen: inout [Position: Cell]) {
        let old = screen
        for y in rect.minY..<rect.maxY {
            let source = y + rows
            let isKnown = (rect.minY..<rect.maxY).contains(source)
            for x in rect.minX..<rect.maxX {
                screen[Position(x: x, y: y)] = isKnown ? old[Position(x: x, y: source)] : Self.unknown
            }
        }
    }
}

private extension ScrollRegionRenderer.Active {
    func matches(_ region: ScrollRegion) -> Bool {
        rect == region.rect && cellHeight == region.cellHeight
    }

    /// Whether the partly visible row is already right, given an unchanged position.
    func shows(_ region: ScrollRegion) -> Bool {
        region.position.isMultiple(of: cellHeight) || keptRow == region.partialRow
    }

    func row(_ index: Int, on screen: [Position: Cell]) -> [Int: Cell]? {
        guard (0..<rect.height).contains(index) else { return nil }
        var cells: [Int: Cell] = [:]
        for x in rect.minX..<rect.maxX {
            guard let cell = screen[Position(x: x, y: rect.y + index)] else { continue }
            guard cell != ScrollRegionRenderer.unknown else { return nil }
            cells[x] = cell
        }
        return cells
    }

    /// The row that would sit above the rectangle after scrolling straight to `region`.
    func keptRow(for region: ScrollRegion, on screen: [Position: Cell]) -> [Int: Cell]? {
        let rows = region.firstRow - firstRow
        return rows == 0 ? keptRow : row(rows - 1, on: screen)
    }
}
