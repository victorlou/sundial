import Domain
import SwiftUI

/// The circle at the start of a row, which carries the item's state (design §3). Only severe has a colour;
/// mild and strong differ by shape. Hidden from VoiceOver: the row's label says the state.
struct TickCircle: View {
    enum Mark: Equatable {
        case open, mild, strong, severe, done, skipped

        init(_ item: TodayItem) {
            self = switch (item.resolution, item.warning) {
            case (.done, _): .done
            case (.skipped, _): .skipped
            case (.open, .none): .open
            case (.open, .mild): .mild
            case (.open, .strong): .strong
            case (.open, .severe): .severe
            }
        }
    }

    let mark: Mark
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 26

    var body: some View {
        let line = max(1.5, size / 13)
        ZStack {
            switch mark {
            case .open:
                ring(line)
            case .mild:
                ring(line)
                Circle().fill(Palette.secondaryLabel).frame(width: size * 0.28, height: size * 0.28)
            case .strong:
                ring(line)
                Circle()
                    .trim(from: 0, to: 0.5)
                    .stroke(Palette.secondaryLabel, style: StrokeStyle(lineWidth: line * 2.2, lineCap: .round))
                    .rotationEffect(.degrees(90))
                    .padding(line * 1.1)
            case .severe:
                Circle().strokeBorder(Palette.warnSevere, lineWidth: line * 1.6)
                Image(systemName: "exclamationmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(Palette.warnSevere)
            case .done:
                Circle().fill(Palette.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(Palette.onAccent)
            case .skipped:
                ring(line)
                Image(systemName: "forward.end")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Palette.secondaryLabel)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .accessibilityHidden(true)
    }

    private func ring(_ line: CGFloat) -> some View {
        Circle().strokeBorder(Palette.ring, lineWidth: line)
    }
}
