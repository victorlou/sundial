import Domain
@testable import Features
import Foundation
import Testing

/// Design §6's words: schedules, stats, the grid's VoiceOver labels, and Recent.
@Suite struct TasksCopyTests {
    static let english = Locale(identifier: "en_US")
    static let slots = FakeStore.slots

    static func version(_ pattern: Pattern, anchor: Anchor = .fixed, slots: [SlotID] = [FakeStore.evening]) -> RuleVersion {
        RuleVersion(
            id: "v", taskId: "t", effectiveFrom: Day.mon, anchor: anchor, pattern: pattern, slotIds: slots,
            missPolicy: anchor == .floating ? .carryOver : .markMissed, assignment: .personal, floatingSeed: anchor == .floating ? Day.mon : nil
        )
    }

    @Test("Schedules", arguments: [
        (version(.days(every: 1, start: Day.mon)), "Every day · Evening"),
        (version(.days(every: 3, start: Day.mon), slots: [FakeStore.morning, FakeStore.evening]), "Every 3 days · Morning, Evening"),
        (version(.weeks(every: 1, on: [.thursday, .monday], start: Day.mon), slots: [FakeStore.anytime]), "Every week on Mon, Thu · Anytime"),
        (version(.weeks(every: 2, on: [.saturday], start: Day.mon)), "Every 2 weeks on Sat · Evening"),
        (version(.months(every: 1, on: .day(15), start: Day.mon)), "Every month on day 15 · Evening"),
        (version(.months(every: 2, on: .weekday(.first, .saturday), start: Day.mon)), "Every 2 months on the first Saturday · Evening"),
        (version(.months(every: 1, on: .weekday(.last, .friday), start: Day.mon)), "Every month on the last Friday · Evening"),
        (version(.days(every: 7, start: Day.mon), anchor: .floating, slots: [FakeStore.anytime]), "7 days after it’s done · Anytime"),
        (version(.weeks(every: 1, on: [], start: Day.mon), anchor: .floating, slots: [FakeStore.anytime]), "1 week after it’s done · Anytime"),
        (version(.months(every: 3, on: nil, start: Day.mon), anchor: .floating, slots: [FakeStore.anytime]), "3 months after it’s done · Anytime"),
        (version(.once(date: nil), slots: [FakeStore.anytime]), "Once · Anytime"),
        (version(.once(date: LogicalDate(year: 2026, month: 10, day: 12))), "Once, Oct 12 · Evening"),
    ] as [(RuleVersion, String)])
    func schedules(version: RuleVersion, text: String) {
        #expect(TasksCopy.schedule(version, slots: Self.slots, locale: Self.english) == text)
    }

    @Test("Stats", arguments: [
        (TaskStat.streak(0), "No streak yet"),
        (.streak(1), "1 in a row"),
        (.streak(12), "12 in a row"),
        (.averageInterval(7), "Every 7 days on average"),
        (.averageInterval(7.25), "Every 7.3 days on average"),
        (.averageInterval(1), "Every day on average"),
    ] as [(TaskStat, String)])
    func stats(stat: TaskStat, text: String) {
        #expect(TasksCopy.stat(stat, locale: Self.english) == text)
    }

    @Test("Each day reads its mark; older weeks read as a summary")
    func gridLabels() {
        #expect(TasksCopy.dayLabel(Day.tue, .done, locale: Self.english) == "Tue, Sep 29, done")
        #expect(TasksCopy.dayLabel(Day.tue, .someSlots, locale: Self.english) == "Tue, Sep 29, some slots done")
        #expect(TasksCopy.dayLabel(Day.tue, .skipped, locale: Self.english) == "Tue, Sep 29, skipped")
        #expect(TasksCopy.dayLabel(Day.tue, .missed, locale: Self.english) == "Tue, Sep 29, missed")
        #expect(TasksCopy.dayLabel(Day.tue, .none, locale: Self.english) == "Tue, Sep 29, nothing recorded")

        let week = Day.mon.startOfWeek
        let marks: [HistoryMark] = [.done, .done, .done, .missed, .done, .done, .done]
        #expect(TasksCopy.weekLabel(week, marks: marks, locale: Self.english) == "Week of Sep 27, 6 of 7 done")
        #expect(TasksCopy.weekLabel(week, marks: [.none, .done, .none, .none, .skipped, .none, .none], locale: Self.english) == "Week of Sep 27, 1 of 2 done")
        #expect(TasksCopy.weekLabel(week, marks: Array(repeating: .none, count: 7), locale: Self.english) == "Week of Sep 27, nothing recorded")
    }

    @Test func recent() {
        let done = OccurrenceAction(id: "a", taskId: "t", kind: .complete, slotId: FakeStore.morning, assigneeProfileId: FakeStore.me,
                                    occurrenceDate: Day.tue, actedOn: Day.tue, actorProfileId: FakeStore.me, isRevoked: true)
        #expect(TasksCopy.recentTitle(done, locale: Self.english) == "Done")
        #expect(TasksCopy.recentDetail(done, slotName: "Morning", locale: Self.english) == "Tue, Sep 29 · Morning")
        #expect(TasksCopy.recentLabel(done, slotName: "Morning", locale: Self.english) == "Done, Tue, Sep 29 · Morning, undone")

        var snooze = done
        snooze.kind = .snooze
        snooze.isRevoked = false
        snooze.snoozeUntil = Day.sat
        #expect(TasksCopy.recentTitle(snooze, locale: Self.english) == "Snoozed until Sat")
        #expect(TasksCopy.recentLabel(snooze, slotName: nil, locale: Self.english) == "Snoozed until Sat, Tue, Sep 29")
        snooze.snoozeUntil = Day.tue + 10
        #expect(TasksCopy.recentTitle(snooze, locale: Self.english) == "Snoozed until Oct 9")
    }
}
