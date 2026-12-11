import Domain
import SwiftUI

/// The last 16 weeks (design §6): one column per week, Sunday to Saturday from the top (DM-23). Done is `accent`,
/// some slots is half-filled (DM-13), skipped is an outline, and missed is a slash in `missed`. A day in the
/// backfill window opens a menu with Done, Skip, or Undo, one set per slot when there are several (DM-31).
struct HistoryGrid: View {
    let weeks: [HistoryWeek]
    let slotName: (SlotID) -> String?
    let onBackfill: (BackfillTarget, ActionKind) -> Void
    let onUndo: (BackfillTarget) -> Void

    @ScaledMetric(relativeTo: .caption2) private var spacing: CGFloat = 3

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            weekdayLabels
            ForEach(weeks, id: \.start) { week in
                column(week)
            }
        }
    }

    private var weekdayLabels: some View {
        VStack(spacing: spacing) {
            ForEach(Weekday.allCases, id: \.self) { weekday in
                Text(EditorCopy.initial(weekday))
                    .font(.caption2)
                    .foregroundStyle(Palette.secondaryLabel)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        // As wide as a week, so every row is as tall as a cell.
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func column(_ week: HistoryWeek) -> some View {
        let older = week.days.filter { !$0.isInWindow && !$0.isFuture }
        let isOlder = week.days.allSatisfy { !$0.isInWindow }
        VStack(spacing: spacing) {
            ForEach(week.days, id: \.date) { day in
                cell(day)
                    .accessibilityHidden(isOlder || day.isFuture)
            }
        }
        .frame(maxWidth: .infinity)
        // An older week reads as one summary; a week that reaches the window reads day by day (design §6).
        .accessibilityElement(children: isOlder ? .ignore : .contain)
        .modifier(WeekSummary(isOlder: isOlder, label: TasksCopy.weekLabel(week.start, marks: older.map(\.mark))))
    }

    @ViewBuilder
    private func cell(_ day: HistoryDay) -> some View {
        let mark = HistoryCell(mark: day.mark, isFuture: day.isFuture)
        if day.targets.isEmpty {
            mark.accessibilityLabel(TasksCopy.dayLabel(day.date, day.mark))
        } else {
            Menu {
                menuItems(day.targets)
            } label: {
                mark
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(TasksCopy.dayLabel(day.date, day.mark))
            .accessibilityHint(L("Done, Skip, or Undo for this day"))
        }
    }

    @ViewBuilder
    private func menuItems(_ targets: [BackfillTarget]) -> some View {
        if targets.count == 1, let target = targets.first {
            actions(target)
        } else {
            ForEach(targets, id: \.lane) { target in
                Section(slotName(target.lane.slotId) ?? L("Anytime")) {
                    actions(target)
                }
            }
        }
    }

    @ViewBuilder
    private func actions(_ target: BackfillTarget) -> some View {
        if target.resolution == .open {
            Button(L("Done"), systemImage: "checkmark.circle") { onBackfill(target, .complete) }
            Button(L("Skip"), systemImage: "forward.end") { onBackfill(target, .skip) }
        } else {
            Button(L("Undo"), systemImage: "arrow.uturn.backward") { onUndo(target) }
        }
    }
}

/// Gives an older week its one-line summary.
private struct WeekSummary: ViewModifier {
    let isOlder: Bool
    let label: String

    func body(content: Content) -> some View {
        if isOlder {
            content.accessibilityLabel(label)
        } else {
            content
        }
    }
}

/// One day's square. Decorative for VoiceOver: the grid reads the day or the week in words.
struct HistoryCell: View {
    let mark: HistoryMark
    let isFuture: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        ZStack {
            if isFuture {
                Color.clear
            } else {
                switch mark {
                case .none:
                    shape.fill(Palette.separator)
                case .done:
                    shape.fill(Palette.accent)
                case .someSlots:
                    shape.fill(Palette.separator)
                    VStack(spacing: 0) {
                        Color.clear
                        Palette.accent
                    }
                    .clipShape(shape)
                case .skipped:
                    shape.strokeBorder(Palette.secondaryLabel, lineWidth: 1.5)
                case .missed:
                    shape.fill(Palette.separator)
                    Slash()
                        .stroke(Palette.missed, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .padding(3)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
    }
}

/// A line from the bottom-left corner to the top-right.
private struct Slash: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
