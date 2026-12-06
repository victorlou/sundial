import SwiftUI

/// Snooze offers Tomorrow, 3 days, 1 week, or a custom number of days (design §4, FR-06).
enum SnoozeChoice: Hashable {
    case days(Int)
    /// Asks for the number of days.
    case custom

    static let presets: [SnoozeChoice] = [.days(1), .days(3), .days(7)]

    var title: String {
        switch self {
        case .days(1): L("Tomorrow")
        case .days(7): L("1 week")
        case .days(let n): String(localized: "\(n) days", bundle: .module)
        case .custom: L("Custom…")
        }
    }

    var accessibilityName: String {
        switch self {
        case .days(1): L("Snooze until tomorrow")
        case .days(let n): String(localized: "Snooze for \(n) days", bundle: .module)
        case .custom: L("Snooze for…")
        }
    }
}

/// The Snooze menu, for the swipe and the long-press menu.
struct SnoozeMenu: View {
    let onSnooze: (SnoozeChoice) -> Void

    var body: some View {
        Menu {
            ForEach(SnoozeChoice.presets + [.custom], id: \.self) { choice in
                Button(choice.title) { onSnooze(choice) }
            }
        } label: {
            Label(L("Snooze"), systemImage: "moon.zzz")
        }
    }
}

/// The custom number of days.
struct CustomSnoozeSheet: View {
    let title: String
    let onSnooze: (Int) -> Void
    @State private var days = 2
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Stepper(value: $days, in: 1...365) {
                    Text(String(localized: "\(days) days", bundle: .module))
                        .monospacedDigit()
                }
            }
            .navigationTitle(L("Snooze \(title)"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Snooze")) {
                        onSnooze(days)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.height(220)])
    }
}

/// A string from the package's catalog (NFR-08). SwiftUI's own `LocalizedStringKey` lookups use the main bundle,
/// so views pass these strings in instead.
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}
