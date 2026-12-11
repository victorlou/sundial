import SwiftUI

/// The appearance setting (FR-63, design §7). It's a preference for the device, so it lives in `UserDefaults`
/// rather than on the profile, and never syncs (architecture §3).
public enum Appearance: String, CaseIterable, Identifiable, Sendable {
    /// Follow the system's light or dark setting. The default.
    case system
    case light
    case dark

    /// The `UserDefaults` key. The raw values are stored, so they never change.
    public static let storageKey = "appearance"

    public var id: Self { self }

    /// What `preferredColorScheme` gets: `nil` follows the system.
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: String {
        switch self {
        case .system: L("System")
        case .light: L("Light")
        case .dark: L("Dark")
        }
    }
}
