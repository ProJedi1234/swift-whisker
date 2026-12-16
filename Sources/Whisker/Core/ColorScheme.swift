import Foundation

/// The terminal's preferred appearance, or unknown when no source is available.
public enum ColorScheme: Sendable, Equatable {
    case light, dark, unknown

    static var system: Self {
        #if os(macOS)
        // A command-line app may never run the main run loop for defaults notifications.
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let style = CFPreferencesCopyValue(
            "AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        return style as? String == "Dark" ? .dark : .light
        #else
        return .unknown
        #endif
    }

    static func background(_ rgb: String) -> Self? {
        let components = rgb.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 3 else { return nil }
        var luminance = 0.0
        for (component, weight) in zip(components, [0.2126, 0.7152, 0.0722]) {
            guard (1...4).contains(component.count), component.allSatisfy(\.isHexDigit),
                  let value = Int(component, radix: 16) else { return nil }
            let channel = Double(value) / Double((1 << (4 * component.count)) - 1)
            let linear = channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            luminance += linear * weight
        }
        // At this luminance black and white have equal contrast.
        return luminance > 0.179 ? .light : .dark
    }
}

private enum ColorSchemeKey: EnvironmentKey {
    static let defaultValue = ColorScheme.unknown
}

extension EnvironmentValues {
    public var colorScheme: ColorScheme {
        get { self[ColorSchemeKey.self] }
        set { self[ColorSchemeKey.self] = newValue }
    }
}
