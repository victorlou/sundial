import SwiftUI

/// The curated icon set (design ADR-015 V-3): plain SF Symbols for a household's routines. The code is the one place
/// that lists them (08).
enum TaskIcons {
    static let all = [
        "mouth", "figure.flexibility", "figure.walk", "figure.mind.and.body", "dumbbell", "pills", "heart", "bed.double",
        "shower", "washer", "dishwasher", "refrigerator", "fork.knife", "cart", "basket", "trash",
        "leaf", "drop", "pawprint", "house", "key", "sparkles", "scissors", "tshirt",
        "wrench.and.screwdriver", "paintbrush", "book", "pencil", "envelope", "phone", "creditcard", "car",
        "bicycle", "sun.max", "moon", "calendar", "stethoscope",
    ]
}

/// Picks one icon, or none.
struct IconPicker: View {
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 12)], spacing: 12) {
                cell(nil)
                ForEach(TaskIcons.all, id: \.self) { cell($0) }
            }
            .padding()
        }
        .background(Palette.background)
        .navigationTitle(L("Icon"))
    }

    private func cell(_ icon: String?) -> some View {
        let isSelected = selection == icon
        return Button {
            selection = icon
            dismiss()
        } label: {
            Group {
                if let icon {
                    Image(systemName: icon)
                        .font(.title2)
                } else {
                    Text(L("None"))
                        .font(.footnote)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(isSelected ? Palette.onAccent : Palette.label)
            .background(isSelected ? Palette.accent : Palette.surface, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(icon.map { $0.replacingOccurrences(of: ".", with: " ") } ?? L("None"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
