import Testing
@testable import Domain

/// Domain model §5.11: how each day reads in history (DM-29, DM-30), what a backfill acts on (DM-31, DM-32),
/// the task's stat (§5.9), and its recent actions (FR-20).
@Suite("§5.11 History")
struct HistoryTests {
    static let me = LaneAssignee.profile(Person.bob)

    static func daily(_ id: TaskID, slots: [SlotID], policy: MissPolicy, from: LogicalDate = Day.mon, _ actions: [OccurrenceAction]) -> TaskRecord {
        TaskRecord(
            task: personalTask(id, "\(id)"),
            versions: [version(id, from: from, .days(every: 1, start: from), slots: slots, policy: policy)],
            actions: actions
        )
    }

    static func sheets(_ actions: [OccurrenceAction]) -> TaskRecord {
        TaskRecord(
            task: personalTask("sheets", "Change sheets"),
            versions: [version("sheets", from: Day.prevMon, anchor: .floating, .days(every: 7, start: Day.prevMon),
                               slots: [SlotFixture.anytime], policy: .carryOver, seed: Day.prevMon)],
            actions: actions
        )
    }

    static func marks(_ record: TaskRecord, today: LogicalDate, _ days: [LogicalDate]) -> [HistoryMark] {
        let engine = RecurrenceEngine(record: record, today: today)
        return days.map { engine.historyMark(on: $0, for: me) }
    }

    // MARK: Marks (DM-29)

    @Test("E1: a habit's missed day is missed; today's open item and the carried and let-go days are blank")
    func e1Marks() {
        let floss = Self.daily("floss", slots: [SlotFixture.evening], policy: .markMissed, [act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.mon)])
        #expect(Self.marks(floss, today: Day.wed, [Day.mon, Day.tue, Day.wed]) == [.done, .missed, .none])

        let plants = TaskRecord(
            task: personalTask("plants", "Water plants"),
            versions: [version("plants", from: Day.mon, .weeks(every: 1, on: [.monday, .thursday], start: Day.mon), slots: [SlotFixture.anytime], policy: .carryOver)],
            actions: []
        )
        #expect(Self.marks(plants, today: Day.wed, [Day.mon, Day.tue, Day.wed]) == [.none, .none, .none])

        let stretch = Self.daily("stretch", slots: [SlotFixture.morning], policy: .vanish, [])
        #expect(Self.marks(stretch, today: Day.wed, [Day.mon, Day.tue]) == [.none, .none])
    }

    @Test("A carried tick shows on the occurrence it targets; the dates it cleared stay blank")
    func carriedTick() {
        let plants = TaskRecord(
            task: personalTask("plants", "Water plants"),
            versions: [version("plants", from: Day.mon, .weeks(every: 1, on: [.monday, .thursday], start: Day.mon), slots: [SlotFixture.anytime], policy: .carryOver)],
            actions: [act(.complete, "plants", slot: SlotFixture.anytime, occurrence: Day.thu, actedOn: Day.fri)]
        )
        #expect(Self.marks(plants, today: Day.sat, [Day.mon, Day.thu, Day.fri]) == [.none, .done, .none])
    }

    @Test("Slots are grouped per day (DM-13)", arguments: [
        ([ActionKind.complete, .complete], HistoryMark.done),
        ([.complete, .skip], .done),
        ([.skip, .skip], .skipped),
        ([.complete, nil], .someSlots),
        ([.skip, nil], .missed),
        ([nil, nil], .missed),
    ] as [([ActionKind?], HistoryMark)])
    func slotsPerDay(kinds: [ActionKind?], mark: HistoryMark) {
        let slots = [SlotFixture.morning, SlotFixture.evening]
        let actions = zip(slots, kinds).compactMap { slot, kind in kind.map { act($0, "h", slot: slot, occurrence: Day.mon) } }
        let record = Self.daily("h", slots: slots, policy: .markMissed, actions)
        #expect(Self.marks(record, today: Day.wed, [Day.mon]) == [mark])
    }

    @Test("Today is blank until something is done; then partly done reads as some slots")
    func today() {
        let slots = [SlotFixture.morning, SlotFixture.evening]
        #expect(Self.marks(Self.daily("h", slots: slots, policy: .markMissed, []), today: Day.wed, [Day.wed]) == [.none])
        let half = Self.daily("h", slots: slots, policy: .markMissed, [act(.complete, "h", slot: SlotFixture.morning, occurrence: Day.wed)])
        #expect(Self.marks(half, today: Day.wed, [Day.wed]) == [.someSlots])
    }

    @Test("Days before the task, after today, and not due are blank; revoked ticks don't count")
    func blankDays() {
        let record = TaskRecord(
            task: personalTask("h", "Habit"),
            versions: [version("h", from: Day.tue, .weeks(every: 1, on: [.tuesday, .thursday], start: Day.tue), slots: [SlotFixture.evening], policy: .markMissed)],
            actions: [
                act(.complete, "h", slot: SlotFixture.evening, occurrence: Day.thu, revoked: true),
                // From another device whose day is ahead (E5).
                act(.complete, "h", slot: SlotFixture.evening, occurrence: Day.sat + 3),
            ]
        )
        #expect(Self.marks(record, today: Day.sat, [Day.mon, Day.wed, Day.thu, Day.sat + 3]) == [.none, .none, .missed, .none])
    }

    @Test("Each day follows the version in effect on it")
    func versions() {
        let record = TaskRecord(
            task: personalTask("h", "Habit"),
            versions: [
                version("h", from: Day.mon, .days(every: 1, start: Day.mon), slots: [SlotFixture.evening], policy: .markMissed),
                version("h", from: Day.wed, .days(every: 1, start: Day.mon), slots: [SlotFixture.evening], policy: .vanish),
            ],
            actions: []
        )
        #expect(Self.marks(record, today: Day.fri, [Day.tue, Day.thu]) == [.missed, .none])
    }

    // MARK: Floating (DM-30)

    @Test("Floating: marks on the days acted on, never missed")
    func floating() {
        let record = Self.sheets([
            act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.prevMon + 7, actedOn: Day.tue),
            act(.skip, "sheets", slot: SlotFixture.anytime, occurrence: Day.tue + 7, actedOn: Day.thu),
            act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.fri, revoked: true),
            act(.snooze, "sheets", slot: SlotFixture.anytime, occurrence: Day.sat, snoozeUntil: Day.sat + 2),
        ])
        #expect(Self.marks(record, today: Day.sat, [Day.mon, Day.tue, Day.thu, Day.fri, Day.sat]) == [.none, .done, .skipped, .none, .none])
    }

    // MARK: Backfill (DM-31, DM-32)

    @Test("A fixed day in the window offers one target per due slot, in slot order")
    func fixedTargets() throws {
        let slots = [SlotFixture.evening, SlotFixture.morning]
        let done = act(.complete, "h", slot: SlotFixture.morning, occurrence: Day.tue)
        let again = act(.complete, "h", slot: SlotFixture.morning, occurrence: Day.tue, id: "ipad")
        let engine = RecurrenceEngine(record: Self.daily("h", slots: slots, policy: .markMissed, [done, again]), today: Day.wed)

        let targets = engine.backfillTargets(on: Day.tue, for: Self.me)
        #expect(targets.map(\.lane.slotId) == slots)
        #expect(targets.map(\.resolution) == [.open, .done])
        #expect(targets.allSatisfy { $0.occurrenceDate == Day.tue && $0.actedOn == Day.tue })
        // Undo revokes both ticks (C1).
        #expect(Set(targets[1].actions.map(\.id)) == [done.id, again.id])
        #expect(targets[0].actions.isEmpty)
    }

    @Test("Only due days in the window: not after today, not before the window, not on a day the task isn't due")
    func window() {
        let record = TaskRecord(
            task: personalTask("h", "Habit"),
            versions: [version("h", from: Day.prevMon - 7, .weeks(every: 1, on: [.monday, .thursday], start: Day.prevMon - 7), slots: [SlotFixture.evening], policy: .markMissed)],
            actions: []
        )
        let engine = RecurrenceEngine(record: record, today: Day.nextMon)
        #expect(engine.backfillTargets(on: Day.nextMon - 7, for: Self.me).count == 1) // The window is today − 7 … today.
        #expect(engine.backfillTargets(on: Day.prevMon + 3, for: Self.me).isEmpty) // A Thursday, 11 days back.
        #expect(engine.backfillTargets(on: Day.fri, for: Self.me).isEmpty)
        #expect(engine.backfillTargets(on: Day.thu, for: Self.me).count == 1)
        #expect(engine.backfillTargets(on: Day.nextMon + 3, for: Self.me).isEmpty)
    }

    @Test("Floating: any day in the window, targeting the day itself; Undo finds what was acted on it")
    func floatingTargets() throws {
        let skip = act(.skip, "sheets", slot: SlotFixture.anytime, occurrence: Day.prevMon + 7, actedOn: Day.tue)
        let engine = RecurrenceEngine(record: Self.sheets([skip]), today: Day.thu)
        let tue = try #require(engine.backfillTargets(on: Day.tue, for: Self.me).first)
        #expect(tue.resolution == .skipped)
        #expect(tue.actions == [skip])
        let wed = try #require(engine.backfillTargets(on: Day.wed, for: Self.me).first)
        #expect(wed.resolution == .open)
        #expect(wed.occurrenceDate == Day.wed)
    }

    @Test("Every target writes an action the engine accepts (DM-07)")
    func targetsAreValid() {
        let records = [
            Self.daily("h", slots: [SlotFixture.morning, SlotFixture.evening], policy: .markMissed, []),
            Self.daily("c", slots: [SlotFixture.anytime], policy: .carryOver, []),
            Self.daily("v", slots: [SlotFixture.anytime], policy: .vanish, []),
            Self.sheets([]),
        ]
        for record in records {
            let engine = RecurrenceEngine(record: record, today: Day.nextWed)
            for day in 0...7 {
                for target in engine.backfillTargets(on: Day.nextWed - day, for: Self.me) {
                    for kind in [ActionKind.complete, .skip] {
                        let action = act(kind, record.task.id, slot: target.lane.slotId, occurrence: target.occurrenceDate, actedOn: target.actedOn)
                        #expect(engine.validate(action).isEmpty, "\(record.task.id) \(target.occurrenceDate) \(kind)")
                    }
                }
            }
        }
    }

    @Test("E5: Bob repairs the day lost in transit by skipping Tue in the floss history")
    func e5Repair() throws {
        let monday = act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.mon)
        let floss = Self.daily("floss", slots: [SlotFixture.evening], policy: .markMissed, [monday])
        let engine = RecurrenceEngine(record: floss, today: Day.wed)
        #expect(engine.historyMark(on: Day.tue, for: Self.me) == .missed)
        #expect(engine.streak(for: Self.me) == 0)

        let target = try #require(engine.backfillTargets(on: Day.tue, for: Self.me).first)
        let skip = act(.skip, "floss", slot: target.lane.slotId, occurrence: target.occurrenceDate, actedOn: target.actedOn)
        let repaired = RecurrenceEngine(record: Self.daily("floss", slots: [SlotFixture.evening], policy: .markMissed, [monday, skip]), today: Day.wed)
        #expect(repaired.historyMark(on: Day.tue, for: Self.me) == .skipped)
        #expect(repaired.streak(for: Self.me) == 1)
    }

    // MARK: Stat (§5.9)

    @Test("A habit shows its streak, a floating task its average, and other tasks nothing")
    func stats() {
        let floss = Self.daily("floss", slots: [SlotFixture.evening], policy: .markMissed, [
            act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.mon),
            act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.tue),
        ])
        #expect(RecurrenceEngine(record: floss, today: Day.wed).stat(for: Self.me) == .streak(2))
        #expect(RecurrenceEngine(record: Self.daily("h", slots: [SlotFixture.evening], policy: .markMissed, []), today: Day.wed).stat(for: Self.me) == .streak(0))

        let sheets = Self.sheets([
            act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.prevMon),
            act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.mon),
        ])
        #expect(RecurrenceEngine(record: sheets, today: Day.wed).stat(for: Self.me) == .averageInterval(7))
        #expect(RecurrenceEngine(record: Self.sheets([]), today: Day.wed).stat(for: Self.me) == nil)

        #expect(RecurrenceEngine(record: Self.daily("c", slots: [SlotFixture.anytime], policy: .carryOver, []), today: Day.wed).stat(for: Self.me) == nil)
        #expect(RecurrenceEngine(record: Self.daily("v", slots: [SlotFixture.anytime], policy: .vanish, []), today: Day.wed).stat(for: Self.me) == nil)
    }

    // MARK: Recent (FR-20)

    @Test("Recent: newest acted-on first, later-made first on the same day, snoozes and undone ones included")
    func recent() {
        let first = act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.mon, id: "1")
        let undone = act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.wed, revoked: true, id: "2")
        let snooze = act(.snooze, "sheets", slot: SlotFixture.anytime, occurrence: Day.wed, snoozeUntil: Day.sat, id: "3")
        let backfill = act(.skip, "sheets", slot: SlotFixture.anytime, occurrence: Day.tue, id: "4")
        let record = Self.sheets([first, undone, snooze, backfill])
        #expect(record.recentActions(limit: 10).map(\.id) == ["3", "2", "4", "1"])
        #expect(record.recentActions(limit: 2).map(\.id) == ["3", "2"])
    }
}
