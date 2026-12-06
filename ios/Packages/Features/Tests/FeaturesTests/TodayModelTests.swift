import Domain
@testable import Features
import Testing

/// Design §3, §4, §8: what Today's gestures write, and how the screen follows the data and the date.
@MainActor
@Suite struct TodayModelTests {
    /// A started model over a fake store. Holds for an hour unless a test says otherwise, so order is deterministic.
    static func running(
        _ records: [TaskRecord], today: LogicalDate = Day.mon, hold: Duration = .seconds(3600),
        _ body: (TodayModel, FakeStore) async throws -> Void
    ) async rethrows {
        let store = FakeStore(records, today: today)
        let model = TodayModel(home: store, tasks: store, actions: store, dates: store, holdDuration: hold)
        let task = Task { await model.start() }
        defer { task.cancel() }
        await eventually("Today to load") { model.content != .loading }
        try await body(model, store)
    }

    static func item(_ model: TodayModel, _ title: String) throws -> TodayItem {
        try #require(model.sections.flatMap(\.items).first { $0.task.title == title })
    }

    static func titles(_ model: TodayModel) -> [[String]] {
        model.sections.map { $0.items.map(\.task.title) }
    }

    @Test func showsSlotsInOrderWithProgress() async throws {
        await Self.running([Tasks.floss, Tasks.stretch, Tasks.plants]) { model, _ in
            #expect(model.date == Day.mon)
            #expect(model.sections.map { $0.slot?.name } == ["Morning", "Evening", "Anytime"])
            #expect(Self.titles(model) == [["Stretch"], ["Floss"], ["Water plants"]])
            #expect(model.progress == (0, 3))
            #expect(model.content == .items)
            #expect(!model.isAllDone)
        }
    }

    @Test func doneWritesACompletionForTodaysOccurrence() async throws {
        try await Self.running([Tasks.floss, Tasks.stretch]) { model, store in
            await model.done(try Self.item(model, "Floss"))
            let draft = try #require(store.drafts.first)
            #expect(draft.kind == .complete)
            #expect(draft.taskId == "floss")
            #expect(draft.slotId == FakeStore.evening)
            #expect(draft.assigneeProfileId == FakeStore.me)
            #expect(draft.occurrenceDate == Day.mon)
            #expect(draft.actedOn == Day.mon)
            #expect(draft.actorProfileId == FakeStore.me)
            #expect(draft.snoozeUntil == nil)
            #expect(model.feedback?.kind == .success)
            await eventually("the tick to show") { (try? Self.item(model, "Floss").resolution) == .done }
            #expect(model.progress == (1, 2))
        }
    }

    @Test func aCarriedItemIsDoneForItsLatestDueDate() async throws {
        try await Self.running([Tasks.plants], today: Day.wed) { model, store in
            let plants = try Self.item(model, "Water plants")
            #expect(plants.daysOverdue == 2)
            await model.done(plants)
            #expect(store.drafts.first?.occurrenceDate == Day.mon)
            #expect(store.drafts.first?.actedOn == Day.wed)
        }
    }

    @Test func resolvingTheLastItemPlaysTheStrongerHaptic() async throws {
        try await Self.running([Tasks.floss, Tasks.stretch]) { model, _ in
            await model.skip(try Self.item(model, "Stretch"))
            #expect(model.feedback?.kind == .soft)
            await eventually { (try? Self.item(model, "Stretch").resolution) == .skipped }
            await model.done(try Self.item(model, "Floss"))
            #expect(model.feedback?.kind == .allDone)
            await eventually { model.isAllDone }
        }
    }

    @Test("Tapping a done item undoes both ticks when two devices ticked it (C1)")
    func undoRevokesBothTicks() async throws {
        try await Self.running([Tasks.floss]) { model, store in
            await model.toggle(try Self.item(model, "Floss"))
            store.insert(OccurrenceAction(
                id: "from-ipad", taskId: "floss", kind: .complete, slotId: FakeStore.evening, assigneeProfileId: FakeStore.me,
                occurrenceDate: Day.mon, actedOn: Day.mon, actorProfileId: FakeStore.me
            ))
            await eventually { (try? Self.item(model, "Floss").resolution) == .done }
            await model.toggle(try Self.item(model, "Floss"))
            #expect(Set(store.revoked) == ["action-1", "from-ipad"])
            await eventually("the item to reopen") { (try? Self.item(model, "Floss").resolution) == .open }
        }
    }

    @Test func tappingASkippedItemUndoesTheSkip() async throws {
        try await Self.running([Tasks.stretch]) { model, store in
            await model.skip(try Self.item(model, "Stretch"))
            #expect(store.drafts.first?.kind == .skip)
            await eventually { (try? Self.item(model, "Stretch").resolution) == .skipped }
            await model.toggle(try Self.item(model, "Stretch"))
            #expect(store.revoked == ["action-1"])
            await eventually { (try? Self.item(model, "Stretch").resolution) == .open }
        }
    }

    @Test("Snooze is offered only for carried and floating items (DM-05)")
    func snoozeOnlyWhereAllowed() async throws {
        try await Self.running([Tasks.floss, Tasks.plants, Tasks.sheets]) { model, store in
            #expect(!model.canSnooze(try Self.item(model, "Floss")))
            #expect(model.canSnooze(try Self.item(model, "Water plants")))
            #expect(model.canSnooze(try Self.item(model, "Change sheets")))
            await model.snooze(try Self.item(model, "Floss"), days: 3)
            #expect(store.drafts.isEmpty)
        }
    }

    @Test func snoozeMovesTheItemToTheFooterAndUnsnoozeBringsItBack() async throws {
        try await Self.running([Tasks.plants, Tasks.floss]) { model, store in
            await model.snooze(try Self.item(model, "Water plants"), days: 3)
            let draft = try #require(store.drafts.first)
            #expect(draft.kind == .snooze)
            #expect(draft.snoozeUntil == Day.thu)
            #expect(model.feedback?.kind == .soft)
            await eventually("the footer") { model.snoozed.count == 1 }
            #expect(model.snoozed.first?.snoozedUntil == Day.thu)
            #expect(Self.titles(model) == [["Floss"]])
            #expect(model.progress == (0, 1))

            await model.unsnooze(try #require(model.snoozed.first))
            await eventually("the item to return") { model.snoozed.isEmpty }
            #expect(Self.titles(model) == [["Floss"], ["Water plants"]])
        }
    }

    @Test("Unsnooze revokes an older snooze outside Today's window too")
    func unsnoozeReadsTheWholeHistory() async throws {
        let plants = Tasks.record(
            "plants", "Water plants", .weeks(every: 1, on: [.monday, .thursday], start: Day.mon), slot: FakeStore.anytime,
            policy: .carryOver,
            actions: [
                snoozeAction("plants", slot: FakeStore.anytime, occurrence: Day.mon, on: Day.mon, until: Day.sat, id: "first"),
                snoozeAction("plants", slot: FakeStore.anytime, occurrence: Day.mon, on: Day.tue, until: Day.fri, id: "second"),
            ]
        )
        try await Self.running([plants], today: Day.wed) { model, store in
            await model.unsnooze(try #require(model.snoozed.first))
            #expect(Set(store.revoked) == ["first", "second"])
            await eventually { model.snoozed.isEmpty }
        }
    }

    @Test("A ticked item stays put briefly, then moves down among the resolved (design §3)")
    func ticksStayPutThenMove() async throws {
        let morning = [
            Tasks.record("a", "Coffee", .days(every: 1, start: Day.mon), slot: FakeStore.morning, policy: .vanish),
            Tasks.record("b", "Stretch", .days(every: 1, start: Day.mon), slot: FakeStore.morning, policy: .vanish),
        ]
        try await Self.running(morning) { model, _ in
            #expect(Self.titles(model) == [["Coffee", "Stretch"]])
            await model.done(try Self.item(model, "Coffee"))
            await eventually { (try? Self.item(model, "Coffee").resolution) == .done }
            #expect(Self.titles(model) == [["Coffee", "Stretch"]])
            model.releaseHold()
            #expect(Self.titles(model) == [["Stretch", "Coffee"]])
        }
    }

    @Test func theHoldEndsByItself() async throws {
        let morning = [
            Tasks.record("a", "Coffee", .days(every: 1, start: Day.mon), slot: FakeStore.morning, policy: .vanish),
            Tasks.record("b", "Stretch", .days(every: 1, start: Day.mon), slot: FakeStore.morning, policy: .vanish),
        ]
        try await Self.running(morning, hold: .milliseconds(50)) { model, _ in
            await model.done(try Self.item(model, "Coffee"))
            await eventually("the order to settle") { Self.titles(model) == [["Stretch", "Coffee"]] }
        }
    }

    @Test("The next day rebuilds Today and expands collapsed slots")
    func nextDay() async throws {
        try await Self.running([Tasks.floss, Tasks.plants]) { model, store in
            model.toggleCollapsed(FakeStore.evening)
            #expect(model.collapsed == [FakeStore.evening])
            await model.done(try Self.item(model, "Floss"))
            await eventually { model.isAllDone == false && (try? Self.item(model, "Floss").resolution) == .done }

            store.setDate(Day.tue)
            await eventually("Tuesday") { model.date == Day.tue }
            #expect(model.collapsed.isEmpty)
            #expect(try Self.item(model, "Floss").resolution == .open)
            #expect(try Self.item(model, "Water plants").daysOverdue == 1)
        }
    }

    @Test func emptyStates() async throws {
        await Self.running([]) { model, _ in
            #expect(model.content == .noTasks)
        }
        // Water plants isn't due on Tuesday once Monday's is done.
        let done = Tasks.record(
            "plants", "Water plants", .weeks(every: 1, on: [.monday, .thursday], start: Day.mon), slot: FakeStore.anytime, policy: .carryOver,
            actions: [OccurrenceAction(id: "x", taskId: "plants", kind: .complete, slotId: FakeStore.anytime, assigneeProfileId: FakeStore.me,
                                       occurrenceDate: Day.mon, actedOn: Day.mon, actorProfileId: FakeStore.me)]
        )
        await Self.running([done], today: Day.tue) { model, _ in
            #expect(model.content == .nothingDue)
        }
    }

    @Test func aFailedWriteShowsOneLine() async throws {
        try await Self.running([Tasks.floss]) { model, store in
            store.failsWrites = true
            await model.done(try Self.item(model, "Floss"))
            #expect(model.errorMessage == "Couldn’t save that. Try again.")
            #expect(model.feedback == nil)
            store.failsWrites = false
            await model.done(try Self.item(model, "Floss"))
            #expect(model.errorMessage == nil)
        }
    }
}
