import Domain
@testable import Features
import Testing

/// Design §5 and domain model §5.1, §5.6: the editor's form, and the rule it writes.
@Suite struct TaskFormTests {
    static let order = [FakeStore.morning, FakeStore.evening, FakeStore.anytime]
    static let scope = Scope.personal(FakeStore.me)

    /// The form an edit opens with, for a rule saved from `draft`.
    static func reopened(_ draft: RuleDraft, today: LogicalDate = Day.mon) -> TaskForm {
        let task = TaskDefinition(id: "task", scope: scope, title: "Task", createdByProfileId: FakeStore.me)
        return TaskForm(task: task, version: FakeStore.version(draft, task: "task"), hasHistory: false, today: today)
    }

    static func rule(
        _ pattern: Pattern, anchor: Anchor = .fixed, policy: MissPolicy, slots: [SlotID] = [FakeStore.morning], seed: LogicalDate? = nil
    ) -> RuleDraft {
        RuleDraft(effectiveFrom: Day.mon, anchor: anchor, pattern: pattern, slotIds: slots, missPolicy: policy, assignment: .personal,
                  floatingSeed: seed)
    }

    @Test("Every kind and pattern comes back as it was saved", arguments: [
        rule(.days(every: 1, start: Day.mon), policy: .markMissed),
        rule(.days(every: 3, start: Day.mon - 1), policy: .vanish, slots: [FakeStore.morning, FakeStore.evening]),
        rule(.weeks(every: 1, on: [.monday, .thursday], start: Day.mon), policy: .carryOver),
        rule(.weeks(every: 2, on: [.saturday], start: Day.mon - 7), policy: .markMissed),
        rule(.months(every: 1, on: .day(15), start: Day.mon), policy: .carryOver),
        rule(.months(every: 3, on: .weekday(.last, .friday), start: Day.mon), policy: .vanish),
        rule(.once(date: Day.fri), policy: .carryOver),
        rule(.once(date: nil), policy: .carryOver, slots: [FakeStore.anytime]),
        rule(.days(every: 7, start: Day.mon), anchor: .floating, policy: .carryOver, seed: Day.wed),
        rule(.weeks(every: 2, on: [], start: Day.mon), anchor: .floating, policy: .carryOver, seed: Day.mon),
        rule(.months(every: 1, on: nil, start: Day.mon), anchor: .floating, policy: .carryOver, seed: Day.mon + 20),
    ])
    func roundTrips(_ saved: RuleDraft) {
        let form = Self.reopened(saved)
        #expect(form.draft(today: Day.mon, slotOrder: Self.order) == saved)
        #expect(form.kind == Preset.matching(anchor: saved.anchor, missPolicy: saved.missPolicy, pattern: saved.pattern))
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order).isEmpty)
    }

    @Test("A new task is a daily Habit in the slot it was given")
    func newTask() {
        let form = TaskForm(today: Day.mon, slot: FakeStore.anytime)
        #expect(form.kind == .habit)
        #expect(form.draft(today: Day.mon, slotOrder: Self.order) == Self.rule(.days(every: 1, start: Day.mon), policy: .markMissed,
                                                                                 slots: [FakeStore.anytime]))
    }

    @Test("The kind shown follows If missed, and Custom when none matches")
    func kindFollowsMissPolicy() {
        var form = TaskForm(today: Day.mon, slot: FakeStore.morning)
        form.setMissPolicy(.carryOver)
        #expect(form.kind == .routineChore)
        form.setMissPolicy(.vanish)
        #expect(form.kind == .niceToDo)
        form.apply(.toDo, today: Day.mon)
        #expect(form.kind == .toDo)
        form.setMissPolicy(.markMissed)
        #expect(form.kind == nil)
    }

    @Test("Picking a kind prefills the repeat, and keeps one the user set")
    func kindPrefillsRepeat() {
        var form = TaskForm(today: Day.mon, slot: FakeStore.morning)
        form.apply(.routineChore, today: Day.mon)
        #expect(form.pattern == .weeks(every: 1, on: [.monday], start: Day.mon))
        form.apply(.everySoOften, today: Day.mon)
        #expect(form.pattern == .days(every: 7, start: Day.mon))

        var custom = TaskForm(today: Day.mon, slot: FakeStore.morning)
        custom.every = 3
        custom.apply(.niceToDo, today: Day.mon)
        #expect(custom.pattern == .days(every: 3, start: Day.mon))
        custom.apply(.toDo, today: Day.mon)
        #expect(custom.pattern == .once(date: nil))
        custom.apply(.habit, today: Day.mon)
        #expect(custom.pattern == .days(every: 1, start: Day.mon))
    }

    @Test("A floating task is always carried over and has one slot (DM-04)")
    func floatingLocks() {
        var form = TaskForm(today: Day.mon, slot: FakeStore.evening)
        form.toggle(FakeStore.morning)
        form.apply(.everySoOften, today: Day.mon, slotOrder: Self.order)
        #expect(form.slotIds == [FakeStore.morning])
        form.setMissPolicy(.vanish)
        #expect(form.missPolicy == .carryOver)
        form.toggle(FakeStore.anytime)
        #expect(form.slotIds == [FakeStore.anytime])
        form.toggle(FakeStore.anytime)
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order)[.slots] == "Pick a slot.")
    }

    @Test("A floating task is due one interval after it was last done, or today")
    func seedFromLastDone() {
        var form = TaskForm(today: Day.mon, slot: FakeStore.anytime)
        form.apply(.everySoOften, today: Day.mon)
        #expect(form.draft(today: Day.mon, slotOrder: Self.order).floatingSeed == Day.mon)
        #expect(form.shownLastDone(today: Day.mon) == Day.mon - 7)
        form.lastDone = Day.mon - 3
        #expect(form.draft(today: Day.mon, slotOrder: Self.order).floatingSeed == Day.fri)
        form.unit = .month
        form.every = 1
        form.lastDone = Day.mon
        #expect(form.draft(today: Day.mon, slotOrder: Self.order).floatingSeed == LogicalDate(year: 2026, month: 10, day: 28))

        let edited = Self.reopened(Self.rule(.days(every: 7, start: Day.mon), anchor: .floating, policy: .carryOver, seed: Day.fri))
        #expect(edited.draft(today: Day.mon, slotOrder: Self.order).floatingSeed == Day.fri)
        #expect(edited.shownLastDone(today: Day.mon) == Day.fri - 7)
    }

    @Test("Each problem shows under its field")
    func errors() {
        var form = TaskForm(today: Day.mon, slot: FakeStore.morning)
        form.title = "  "
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order) == [.title: "Add a title."])
        form.title = " Floss "
        #expect(form.trimmedTitle == "Floss")
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order).isEmpty)

        form.unit = .week
        form.weekdays = []
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order) == [.repeats: "Pick at least one day."])
        form.weekdays = [.friday]
        form.every = 0
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order) == [.repeats: "Repeat at least every 1."])

        form.apply(.toDo, today: Day.mon)
        form.dueDate = Day.mon - 1
        #expect(form.errors(today: Day.mon, scope: Self.scope, slotOrder: Self.order) == [.repeats: "Pick today or a later date."])
    }
}
