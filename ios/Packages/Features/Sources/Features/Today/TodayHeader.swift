import Domain
import SwiftUI

/// The weekday as the large title, the date, and the sun's path (design §4). No count is shown until the path
/// is tapped; VoiceOver always reads it.
struct TodayHeader: View {
    let date: LogicalDate
    let resolved: Int
    let total: Int

    @State private var showsCount = false
    @State private var hideCount: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(TodayCopy.weekday(date))
                .displayFont()
                .foregroundStyle(Palette.label)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: showsCount ? TodayCopy.dateWithCount(date, resolved, of: total) : TodayCopy.monthDay(date))
                .font(.subheadline)
                .foregroundStyle(Palette.secondaryLabel)
                .contentTransition(.opacity)
                .accessibilityLabel(TodayCopy.monthDay(date))
            SunPath(progress: total == 0 ? 0 : Double(resolved) / Double(total))
                .padding(.top, 8)
                .contentShape(Rectangle())
                .onTapGesture(perform: revealCount)
                .accessibilityElement()
                .accessibilityLabel(TodayCopy.progress(resolved, of: total))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func revealCount() {
        withAnimation(.easeOut(duration: 0.2)) { showsCount = true }
        hideCount?.cancel()
        hideCount = Task {
            guard (try? await Task.sleep(for: .seconds(2.5))) != nil else { return }
            withAnimation(.easeIn(duration: 0.3)) { showsCount = false }
        }
    }
}
