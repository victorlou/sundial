import Domain
@testable import Features
import Testing

/// Design §6: the Tasks list and a task's detail, with what backfill writes.
@MainActor
@Suite struct TasksModelTests {
    static func listing(_ records: [TaskRecord], today: LogicalDate = Day.wed, _ body: (TasksModel, FakeStore) async throws -> Void) async rethrows {
        let store = FakeStore(records, today: today)
        let model = TasksModel(home: store, tasks: store, actions: store, dates: store)
        let task = Task { await model.start() }
        defer { task.cancel() }
        await eventually("the list to load") { model.content != .loading }
        try await body(model, store)
    }

    static func detail(_ records: [TaskRecord], of id: TaskID, today: LogicalDate = Day.wed, _ body: (TaskDetailModel, FakeStore) async throws -> Void) async rethrows {
        let store = FakeStore(records, today: today)
        let model = TaskDetailModel(id, home: store, tasks: store, actions: store, dates: store)
        let task = Task { await model.start() }
        defer { task.cancel() }
        await eventually("the detail to load") { !model.weeks.isEmpty || model.isMissing }
        try await body(model, store)
    }

    static func tick(_ task: TaskID, _ slot: SlotID, _ day: LogicalDate, kind: ActionKind = .complete, id: String, revoked: Bool = false) -> OccurrenceAction {
        OccurrenceAction(
            id: ActionID(rawValue: id), taskId: task, kind: kind, slotId: slot, assigneeProfileId: FakeStore.me, occurrenceDate: day,
            actedOn: day, actorProfileId: FakeStore.me, isRevoked: revoked
        )
    }

    static func flossDone(_ days: [LogicalDate]) -> TaskRecord {
        var floss = Tasks.floss
        floss.actions = days.enumerated().map { Self.tick("floss", FakeStore.evening, $1, id: "f\($0)") }
        return floss
    }

    // MARK: List

    @Test func listsTasksWithScheduleAndStatAndArchivedApart() async throws {
        var old = Tasks.stretch
        old.task.isArchived = true
        await Self.listing([Self.flossDone([Day.mon, Day.tue]), Tasks.plants, old]) { model, _ in
            #expect(model.content == .tasks)
            #expect(model.active.map(\.task.title) == ["Floss", "Water plants"])
            #expect(model.active.map(\.stat) == [.streak(2), nil])
            #expect(model.active.first?.schedule == "Every day · Evening")
            #expect(model.archived.map(\.task.title) == ["Stretch"])
        }
    }

    @Test func anEmptyListSaysSo() async {
        await Self.listing([]) { model, _ in
            #expect(model.content == .noTasks)
        }
    }

    @Test func theListFollowsWrites() async {
        await Self.listing([Tasks.floss]) { model, store in
            #expect(model.active.first?.stat == .streak(0))
            store.insert(Self.tick("floss", FakeStore.evening, Day.tue, id: "late"))
            await eventually("the streak to grow") { model.active.first?.stat == .streak(1) }
        }
    }

    // MARK: Detail

    @Test func theDetailShowsSixteenWeeksEndingThisWeek() async throws {
        try await Self.detail([Self.flossDone([Day.mon])], of: "floss") { model, _ in
            #expect(model.title == "Floss")
            #expect(model.stat == .streak(0))
            #expect(model.schedule == "Every day · Evening")
            #expect(model.weeks.count == 16)
            let last = try #require(model.weeks.last)
            #expect(last.start == Day.wed.startOfWeek)
            let days = Dictionary(uniqueKeysWithValues: model.weeks.flatMap(\.days).map { ($0.date, $0) })
            #expect(days[Day.mon]?.mark == .done)
            #expect(days[Day.tue]?.mark == .missed)
            #expect(days[Day.wed]?.mark == HistoryMark.none)
            #expect(days[Day.thu]?.isFuture == true)
            #expect(days[Day.wed - 7]?.isInWindow == true)
            #expect(days[Day.wed - 8]?.isInWindow == false)
            // Floss starts on Mon, so nothing before it can be backfilled.
            #expect(days[Day.mon - 1]?.targets.isEmpty == true)
            #expect(days[Day.tue]?.targets.count == 1)
        }
    }

    @Test("Backfill Done writes an action for that day, and the grid shows it")
    func backfillDone() async throws {
        try await Self.detail([Self.flossDone([Day.mon])], of: "floss") { model, store in
            let tue = try #require(model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.targets.first)
            await model.backfill(tue, .complete)
            let draft = try #require(store.drafts.first)
            #expect(draft.kind == .complete)
            #expect(draft.occurrenceDate == Day.tue)
            #expect(draft.actedOn == Day.tue)
            #expect(draft.slotId == FakeStore.evening)
            #expect(draft.assigneeProfileId == FakeStore.me)
            await eventually("Tue to show done") { model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.mark == .done }
            #expect(model.stat == .streak(2))
        }
    }

    @Test("Undo on a day revokes every action behind it (C1)")
    func backfillUndo() async throws {
        var floss = Tasks.floss
        floss.actions = [Self.tick("floss", FakeStore.evening, Day.tue, id: "phone"), Self.tick("floss", FakeStore.evening, Day.tue, id: "ipad")]
        try await Self.detail([floss], of: "floss") { model, store in
            let tue = try #require(model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.targets.first)
            #expect(tue.resolution == .done)
            await model.undo(tue)
            #expect(Set(store.revoked) == ["phone", "ipad"])
            await eventually("Tue to show missed") { model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.mark == .missed }
        }
    }

    @Test("A floating task can be backfilled on any day in the window, for that day (DM-30)")
    func floatingBackfill() async throws {
        try await Self.detail([Tasks.sheets], of: "sheets") { model, store in
            let tue = try #require(model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.targets.first)
            await model.backfill(tue, .skip)
            let draft = try #require(store.drafts.first)
            #expect(draft.kind == .skip)
            #expect(draft.occurrenceDate == Day.tue)
            #expect(draft.actedOn == Day.tue)
            await eventually("Tue to show skipped") { model.weeks.flatMap(\.days).first { $0.date == Day.tue }?.mark == .skipped }
        }
    }

    @Test func recentListsUndoneActionsAndSnoozesNewestFirst() async throws {
        var sheets = Tasks.sheets
        sheets.actions = [
            Self.tick("sheets", FakeStore.anytime, Day.mon, id: "done"),
            Self.tick("sheets", FakeStore.anytime, Day.tue, id: "undone", revoked: true),
            snoozeAction("sheets", slot: FakeStore.anytime, occurrence: Day.tue, on: Day.tue, until: Day.fri, id: "snooze"),
        ]
        try await Self.detail([sheets], of: "sheets") { model, _ in
            #expect(model.recent.map(\.id.rawValue) == ["snooze", "undone", "done"])
            #expect(!model.namesSlots)
        }
    }

    @Test func aMissingTaskSaysSo() async {
        await Self.detail([], of: "gone") { model, _ in
            #expect(model.isMissing)
        }
    }
}
