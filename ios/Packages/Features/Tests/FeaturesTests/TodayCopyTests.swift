import Domain
@testable import Features
import Foundation
import Testing

/// Design §3's table, row by row: the tag and the VoiceOver label for each state.
@Suite struct TodayCopyTests {
    static let english = Locale(identifier: "en_US")

    /// An item in the given state, built by the engine so it's one Today could really show.
    static func item(_ title: String, warning: WarningLevel = .none, days: Int = 0, resolution: Resolution = .open, snoozedUntil: LogicalDate? = nil) -> TodayItem {
        let lane = Lane(taskId: "t", assignee: .profile(FakeStore.me), slotId: FakeStore.anytime)
        let state = LaneState(
            lane: lane, occurrenceDate: Day.mon, resolution: resolution, overdueSince: days > 0 ? Day.mon : nil, daysOverdue: days,
            nominalPeriod: 7, snoozedUntil: snoozedUntil
        )
        let task = TaskDefinition(id: "t", scope: .personal(FakeStore.me), title: title, createdByProfileId: FakeStore.me)
        return TodayItem(task: task, state: state, warning: warning)
    }

    @Test("Each state's tag and VoiceOver label", arguments: [
        (item("Floss"), nil, "Floss, not done"),
        (item("Descale kettle", warning: .mild, days: 1), "1 day late", "Descale kettle, 1 day late, mild"),
        (item("Descale kettle", warning: .strong, days: 2), "2 days late", "Descale kettle, 2 days late, strong"),
        (item("Descale kettle", warning: .severe, days: 9), "9 days late", "Descale kettle, 9 days late, severe"),
        (item("Make coffee", resolution: .done), nil, "Make coffee, done"),
        (item("Stretch", resolution: .skipped), "Skipped", "Stretch, skipped"),
    ] as [(TodayItem, String?, String)])
    func states(item: TodayItem, tag: String?, label: String) {
        #expect(TodayCopy.tag(for: item, locale: Self.english) == tag)
        #expect(TodayCopy.accessibilityLabel(for: item, today: Day.wed, locale: Self.english) == label)
    }

    @Test("Snoozed: the weekday within a week, else the date")
    func snoozed() {
        let soon = Self.item("Change sheets", snoozedUntil: Day.sat)
        #expect(TodayCopy.accessibilityLabel(for: soon, today: Day.wed, locale: Self.english) == "Change sheets, snoozed, back Saturday")
        #expect(TodayCopy.back(Day.sat, today: Day.wed, locale: Self.english) == "Back Sat")
        let later = LogicalDate(year: 2026, month: 10, day: 12)
        #expect(TodayCopy.back(later, today: Day.wed, locale: Self.english) == "Back Oct 12")
        let far = Self.item("Change sheets", snoozedUntil: later)
        #expect(TodayCopy.accessibilityLabel(for: far, today: Day.wed, locale: Self.english) == "Change sheets, snoozed, back October 12")
        // Six days ahead is still a weekday; seven would name the same weekday as today.
        #expect(TodayCopy.back(Day.wed + 6, today: Day.wed, locale: Self.english) == "Back Tue")
        #expect(TodayCopy.back(Day.wed + 7, today: Day.wed, locale: Self.english) == "Back Oct 7")
    }

    @Test func headerAndCounts() {
        #expect(TodayCopy.weekday(Day.mon, locale: Self.english) == "Monday")
        #expect(TodayCopy.monthDay(Day.mon, locale: Self.english) == "September 28")
        #expect(TodayCopy.dateWithCount(Day.mon, 4, of: 9, locale: Self.english) == "September 28 · 4 of 9")
        #expect(TodayCopy.progress(4, of: 9, locale: Self.english) == "4 of 9 done")
        #expect(TodayCopy.left(1, locale: Self.english) == "1 left")
        #expect(TodayCopy.left(0, locale: Self.english) == "Done")
        #expect(SnoozeChoice.days(3).title == "3 days")
        #expect(SnoozeChoice.days(1).accessibilityName == "Snooze until tomorrow")
    }

    @Test func tickMarks() {
        #expect(TickCircle.Mark(Self.item("a")) == .open)
        #expect(TickCircle.Mark(Self.item("a", warning: .mild, days: 1)) == .mild)
        #expect(TickCircle.Mark(Self.item("a", warning: .strong, days: 2)) == .strong)
        #expect(TickCircle.Mark(Self.item("a", warning: .severe, days: 9)) == .severe)
        #expect(TickCircle.Mark(Self.item("a", resolution: .done)) == .done)
        #expect(TickCircle.Mark(Self.item("a", resolution: .skipped)) == .skipped)
    }

    @Test("The bundled Newsreader loads")
    func displayFont() {
        #expect(DisplayFont.descriptor != nil)
    }
}
