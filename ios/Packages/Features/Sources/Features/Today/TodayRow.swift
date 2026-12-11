import Domain
import SwiftUI

/// One item: the circle, the optional icon, the title, and the tag (design §3, §4). Done and Undo are on the
/// circle; Skip and Snooze on the swipe and the long-press menu. Each is also a VoiceOver action.
struct TodayRow: View {
    let item: TodayItem
    let today: LogicalDate
    let canSnooze: Bool
    let onToggle: () -> Void
    let onSkip: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onEdit: () -> Void
    /// Opens the task's detail (design §6): a tap on the row, and *History*.
    let onOpen: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isResolved: Bool { item.resolution != .open }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onToggle) { TickCircle(mark: TickCircle.Mark(item)) }
                .buttonStyle(.plain)
            if let icon = item.task.icon {
                Image(systemName: icon)
                    .foregroundStyle(Palette.secondaryLabel)
                    .accessibilityHidden(true)
            }
            // At accessibility sizes the tag goes under the title, so neither is cut short.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(item.task.title)
                    .foregroundStyle(isResolved ? Palette.secondaryLabel : Palette.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let tag = TodayCopy.tag(for: item) {
                    Text(tag)
                        .font(.subheadline.weight(item.warning == .severe ? .semibold : .regular))
                        .foregroundStyle(item.warning == .severe ? Palette.warnSevere : Palette.secondaryLabel)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .padding(.vertical, 4)
        // The circle keeps its own tap; the rest of the row opens the detail.
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !isResolved {
                Button(L("Skip"), action: onSkip)
                    .tint(Palette.secondaryLabel)
                if canSnooze {
                    SnoozeMenu(onSnooze: onSnooze)
                        .tint(Palette.accent)
                }
            }
        }
        .contextMenu {
            if isResolved {
                Button(L("Undo"), systemImage: "arrow.uturn.backward", action: onToggle)
            } else {
                Button(L("Done"), systemImage: "checkmark.circle", action: onToggle)
                Button(L("Skip"), systemImage: "forward.end", action: onSkip)
                if canSnooze { SnoozeMenu(onSnooze: onSnooze) }
            }
            Divider()
            Button(L("Edit"), systemImage: "pencil", action: onEdit)
            Button(L("History"), systemImage: "calendar", action: onOpen)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TodayCopy.accessibilityLabel(for: item, today: today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onToggle() }
        .accessibilityAction(named: isResolved ? L("Undo") : L("Done")) { onToggle() }
        .accessibilityActions {
            if !isResolved {
                Button(L("Skip"), action: onSkip)
                if canSnooze {
                    ForEach(SnoozeChoice.presets, id: \.self) { choice in
                        Button(choice.accessibilityName) { onSnooze(choice) }
                    }
                }
            }
            Button(L("Edit"), action: onEdit)
            Button(L("History"), action: onOpen)
        }
    }
}
