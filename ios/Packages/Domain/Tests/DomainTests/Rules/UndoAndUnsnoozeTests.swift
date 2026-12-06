import Testing
@testable import Domain

/// What Today's Undo and Unsnooze revoke (E6, §5.8): `resolvingActions(of:)` and `activeSnoozes(of:)`.
/// Revoking what they return must bring back the Today from before the action.
@Suite("Undo and Unsnooze")
struct UndoAndUnsnoozeTests {
    static func adding(_ actions: [OccurrenceAction], to task: TaskID, in records: [TaskRecord]) -> [TaskRecord] {
        records.map { record in
            record.task.id == task
                ? TaskRecord(task: record.task, versions: record.versions, actions: record.actions + actions)
                : record
        }
    }

    static func revoking(_ actions: [OccurrenceAction], in records: [TaskRecord]) -> [TaskRecord] {
        let ids = Set(actions.map(\.id))
        return records.map { record in
            TaskRecord(task: record.task, versions: record.versions, actions: record.actions.map { action in
                var action = action
                if ids.contains(action.id) { action.isRevoked = true }
                return action
            })
        }
    }

    static func engine(_ task: TaskID, _ records: [TaskRecord], _ date: LogicalDate) -> RecurrenceEngine {
        RecurrenceEngine(record: records.first { $0.task.id == task }!, today: date)
    }

    @Test("Undo after one tick, two ticks (C1), or a skip leaves Today as it was", arguments: 0..<21)
    func undoRestoresToday(offset: Int) throws {
        let date = Day.mon + offset
        let records = UndoPropertyTests.records
        let before = UndoPropertyTests.today(records, date)
        for item in before.allItems where item.resolution == .open {
            #expect(Self.engine(item.task.id, records, date).resolvingActions(of: item.lane).isEmpty)
            let tick = { (kind: ActionKind, id: String) in
                act(kind, item.task.id, slot: item.lane.slotId, occurrence: item.occurrenceDate, actedOn: date, id: id)
            }
            for actions in [[tick(.complete, "a")], [tick(.complete, "a"), tick(.complete, "b")], [tick(.skip, "a")]] {
                let acted = Self.adding(actions, to: item.task.id, in: records)
                let undo = Self.engine(item.task.id, acted, date).resolvingActions(of: item.lane)
                #expect(Set(undo.map(\.id)) == Set(actions.map(\.id)), "\(actions.count) on \(item.task.title) at \(date)")
                #expect(UndoPropertyTests.today(Self.revoking(undo, in: acted), date) == before, "\(item.task.title) at \(date)")
            }
        }
    }

    @Test("Undo leaves alone a backfill of an earlier date acted on today")
    func undoKeepsBackfill() {
        let floss = UndoPropertyTests.records[0]
        let lane = Lane(taskId: "floss", assignee: .profile(Person.bob), slotId: SlotFixture.evening)
        let backfill = act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.tue, actedOn: Day.wed, id: "backfill")
        let today = act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.wed, id: "today")
        let record = TaskRecord(task: floss.task, versions: floss.versions, actions: floss.actions + [backfill, today])
        #expect(RecurrenceEngine(record: record, today: Day.wed).resolvingActions(of: lane).map(\.id) == ["today"])
    }

    @Test("Undo finds a tick recorded under a slot ID from before a remap")
    func undoAcrossRemap() {
        let old: SlotID = "old-anytime"
        let record = TaskRecord(
            task: personalTask("sheets", "Change sheets"),
            versions: [
                version("sheets", from: Day.prevMon, anchor: .floating, .days(every: 7, start: Day.prevMon), slots: [old],
                        policy: .carryOver, seed: Day.prevMon),
                version("sheets", from: Day.tue, anchor: .floating, .days(every: 7, start: Day.prevMon), slots: [SlotFixture.anytime],
                        policy: .carryOver, seed: Day.prevMon, slotMap: [old: SlotFixture.anytime]),
            ],
            actions: [act(.complete, "sheets", slot: old, occurrence: Day.prevMon, actedOn: Day.wed, id: "tick")]
        )
        let lane = Lane(taskId: "sheets", assignee: .profile(Person.bob), slotId: SlotFixture.anytime)
        #expect(RecurrenceEngine(record: record, today: Day.wed).resolvingActions(of: lane).map(\.id) == ["tick"])
    }

    @Test("Unsnooze after a snooze leaves Today as it was", arguments: 0..<21)
    func unsnoozeRestoresToday(offset: Int) {
        let date = Day.mon + offset
        let records = UndoPropertyTests.records
        let before = UndoPropertyTests.today(records, date)
        for item in before.allItems where item.resolution == .open {
            let engine = Self.engine(item.task.id, records, date)
            guard engine.version(on: date)!.allowsSnooze else { continue }
            #expect(engine.activeSnoozes(of: item.lane).isEmpty)
            let snooze = act(.snooze, item.task.id, slot: item.lane.slotId, occurrence: item.occurrenceDate, actedOn: date,
                             snoozeUntil: date + 3, id: "snooze")
            let snoozed = Self.adding([snooze], to: item.task.id, in: records)
            #expect(UndoPropertyTests.today(snoozed, date) != before)
            let active = Self.engine(item.task.id, snoozed, date).activeSnoozes(of: item.lane)
            #expect(active.map(\.id) == ["snooze"], "\(item.task.title) at \(date)")
            #expect(UndoPropertyTests.today(Self.revoking(active, in: snoozed), date) == before, "\(item.task.title) at \(date)")
        }
    }

    @Test("Unsnooze also revokes an earlier snooze that would take over")
    func unsnoozeRevokesEarlierSnooze() {
        let lane = PresetWarningSnoozeTests.lane
        let record = PresetWarningSnoozeTests.plants([
            PresetWarningSnoozeTests.snooze(on: Day.mon, until: Day.sat),
            PresetWarningSnoozeTests.snooze(on: Day.tue, until: Day.fri),
            // Run out, so it stays.
            PresetWarningSnoozeTests.snooze(on: Day.prevMon, until: Day.tue),
        ])
        let active = RecurrenceEngine(record: record, today: Day.wed).activeSnoozes(of: lane)
        #expect(Set(active.map(\.snoozeUntil)) == [Day.sat, Day.fri])
        let unsnoozed = Self.revoking(active, in: [record])[0]
        #expect(RecurrenceEngine(record: unsnoozed, today: Day.wed).state(of: lane)?.isSnoozed == false)
    }

    // MARK: The snoozed list under Today

    @Test("Snoozed items are listed apart, soonest back first, and only the viewer's")
    func snoozedList() {
        let snooze = { (task: TaskID, until: LogicalDate, owner: ProfileID) in
            act(.snooze, task, slot: SlotFixture.anytime, for: owner, occurrence: Day.mon, actedOn: Day.tue, snoozeUntil: until)
        }
        func plants(_ id: TaskID, _ title: String, owner: ProfileID = Person.bob, until: LogicalDate) -> TaskRecord {
            TaskRecord(
                task: personalTask(id, title, owner: owner),
                versions: [version(id, from: Day.mon, .weeks(every: 1, on: [.monday], start: Day.mon), slots: [SlotFixture.anytime], policy: .carryOver)],
                actions: [snooze(id, until, owner)]
            )
        }
        let records = [
            plants("a", "Water plants", until: Day.sat),
            plants("b", "Descale kettle", until: Day.thu),
            plants("c", "Alice's plants", owner: Person.alice, until: Day.thu),
            TodayTests.daily("d", "Floss", slot: SlotFixture.evening),
        ]
        let list = TodayBuilder.snoozed(viewer: Person.bob, date: Day.wed, tasks: records)
        #expect(list.map(\.task.title) == ["Descale kettle", "Water plants"])
        #expect(list.map(\.snoozedUntil) == [Day.thu, Day.sat])
        let today = TodayBuilder.build(viewer: Person.bob, date: Day.wed, tasks: records, slots: SlotFixture.all)
        #expect(today.allItems.map(\.task.title) == ["Floss"])
        #expect(today.allItems.allSatisfy { $0.snoozedUntil == nil })
    }
}
