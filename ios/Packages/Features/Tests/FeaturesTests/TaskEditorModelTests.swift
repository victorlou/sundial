import Domain
@testable import Features
import Testing

/// Design §5, FR-18, DM-28: what the editor writes through the repositories.
@MainActor
@Suite struct TaskEditorModelTests {
    static func loaded(_ mode: TaskEditorModel.Mode, _ store: FakeStore) async throws -> TaskEditorModel {
        let model = TaskEditorModel(mode, home: store, tasks: store, dates: store)
        await model.load()
        return model
    }

    static func completion(_ task: TaskID, slot: SlotID, on day: LogicalDate) -> OccurrenceAction {
        OccurrenceAction(
            id: ActionID(rawValue: "\(task.rawValue)-\(day)"), taskId: task, kind: .complete, slotId: slot, assigneeProfileId: FakeStore.me,
            occurrenceDate: day, actedOn: day, actorProfileId: FakeStore.me
        )
    }

    @Test func newTaskWritesTheDraft() async throws {
        let store = FakeStore([], today: Day.wed)
        let model = try await Self.loaded(.new, store)
        #expect(model.slots.map(\.name) == ["Morning", "Evening", "Anytime"])
        #expect(model.form?.slotIds == [FakeStore.anytime])
        model.form?.title = " Read "
        model.form?.notes = "  "
        model.form?.icon = "book"
        #expect(await model.save())

        let created = try #require(store.created.first)
        #expect(created.task == TaskDraft(scope: .personal(FakeStore.me), title: "Read", notes: nil, icon: "book",
                                          createdByProfileId: FakeStore.me))
        #expect(created.rule == RuleDraft(
            effectiveFrom: Day.wed, anchor: .fixed, pattern: .days(every: 1, start: Day.wed), slotIds: [FakeStore.anytime],
            missPolicy: .markMissed, assignment: .personal, floatingSeed: nil
        ))
    }

    @Test func titleOnlyEditWritesNoVersion() async throws {
        let store = FakeStore([Tasks.floss], today: Day.wed)
        let model = try await Self.loaded(.edit("floss"), store)
        #expect(model.form?.kind == .habit)
        model.form?.title = "Floss teeth"
        #expect(await model.save())
        #expect(store.updated.map(\.title) == ["Floss teeth"])
        #expect(store.saved.isEmpty)
    }

    @Test func unchangedEditWritesNothing() async throws {
        let store = FakeStore([Tasks.plants], today: Day.wed)
        let model = try await Self.loaded(.edit("plants"), store)
        #expect(await model.save())
        #expect(store.updated.isEmpty && store.saved.isEmpty)
    }

    @Test("Moving a ticked task writes a remap, so it stays done (DM-28)")
    func slotMoveWritesRemap() async throws {
        var floss = Tasks.floss
        floss.actions = [Self.completion("floss", slot: FakeStore.evening, on: Day.wed)]
        let store = FakeStore([floss], today: Day.wed)
        let model = try await Self.loaded(.edit("floss"), store)
        model.form?.toggle(FakeStore.evening)
        model.form?.toggle(FakeStore.morning)
        #expect(await model.save())

        let saved = try #require(store.saved.first)
        #expect(saved.task == "floss")
        #expect(saved.rule.effectiveFrom == Day.wed)
        #expect(saved.rule.slotIds == [FakeStore.morning])
        #expect(saved.rule.slotMap == [FakeStore.evening: FakeStore.morning])
        #expect(store.updated.isEmpty)
        let record = try #require(try await store.record(of: "floss"))
        let lane = Lane(taskId: "floss", assignee: .profile(FakeStore.me), slotId: FakeStore.morning)
        #expect(RecurrenceEngine(record: record, today: Day.wed).state(of: lane)?.resolution == .done)
    }

    @Test func weekdayChangeWritesAVersionFromToday() async throws {
        let store = FakeStore([Tasks.plants], today: Day.wed)
        let model = try await Self.loaded(.edit("plants"), store)
        #expect(model.form?.weekdays == [.monday, .thursday])
        model.form?.weekdays = [.tuesday, .friday]
        #expect(await model.save())
        let saved = try #require(store.saved.first)
        #expect(saved.rule.pattern == .weeks(every: 1, on: [.tuesday, .friday], start: Day.mon))
        #expect(saved.rule.effectiveFrom == Day.wed && saved.rule.slotMap == nil)
    }

    @Test func archiveCallsTheRepository() async throws {
        let store = FakeStore([Tasks.floss], today: Day.wed)
        let model = try await Self.loaded(.edit("floss"), store)
        #expect(await model.archive())
        #expect(store.archived == ["floss"])
    }

    @Test func blankTitleTurnsSaveOff() async throws {
        let store = FakeStore([], today: Day.wed)
        let model = try await Self.loaded(.new, store)
        #expect(!model.canSave)
        #expect(model.errors[.title] == "Add a title.")
        model.form?.title = "Read"
        #expect(model.canSave)
        model.form?.title = "   "
        #expect(!model.canSave)
        #expect(await model.save() == false)
        #expect(store.created.isEmpty)
    }

    @Test func failuresShowOneLine() async throws {
        let missing = try await Self.loaded(.edit("gone"), FakeStore([], today: Day.wed))
        #expect(missing.form == nil)
        #expect(missing.errorMessage == "This task can’t be found.")

        let store = FakeStore([Tasks.floss], today: Day.wed)
        let model = try await Self.loaded(.edit("floss"), store)
        store.failsWrites = true
        model.form?.title = "Floss teeth"
        #expect(await model.save() == false)
        #expect(model.errorMessage == "Couldn’t save the task. Try again.")
        #expect(await model.archive() == false)
        #expect(model.errorMessage == "Couldn’t archive the task. Try again.")
    }
}
