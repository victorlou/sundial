import Testing
@testable import Domain

/// What an edit writes (§2.7, §5.10, DM-25, DM-28), each result checked by running the engine on it.
@Suite("Rule edits")
struct RuleEditTests {
    /// The editor's draft: today's version as it is, with the given changes.
    static func draft(from version: RuleVersion, on today: LogicalDate, slots: [SlotID]? = nil, pattern: Pattern? = nil) -> RuleDraft {
        RuleDraft(
            effectiveFrom: today, anchor: version.anchor, pattern: pattern ?? version.pattern, slotIds: slots ?? version.slotIds,
            missPolicy: version.missPolicy, assignment: version.assignment, floatingSeed: version.floatingSeed
        )
    }

    /// Saves the draft as Data would: same-day saves replace the row.
    static func saving(_ draft: RuleDraft, to record: TaskRecord) -> TaskRecord {
        let id = record.task.id
        let saved = version(id, from: draft.effectiveFrom, anchor: draft.anchor, draft.pattern, slots: draft.slotIds,
                            policy: draft.missPolicy, seed: draft.floatingSeed, slotMap: draft.slotMap)
        return TaskRecord(task: record.task, versions: record.versions.filter { $0.effectiveFrom != draft.effectiveFrom } + [saved],
                          actions: record.actions)
    }

    static func edit(_ record: TaskRecord, on today: LogicalDate, slots: [SlotID]) throws -> (RuleDraft, TaskRecord) {
        let current = try #require(RecurrenceEngine(record: record, today: today).version(on: today))
        let result = try #require(RuleEdit.version(for: draft(from: current, on: today, slots: slots), record: record, today: today))
        return (result, saving(result, to: record))
    }

    static func lane(_ task: TaskID, _ slot: SlotID) -> Lane {
        Lane(taskId: task, assignee: .profile(Person.bob), slotId: slot)
    }

    @Test("An unchanged rule writes nothing, so a title-only edit adds no version")
    func unchanged() throws {
        let floss = TodayTests.daily("floss", "Floss", slot: SlotFixture.evening, policy: .markMissed)
        let current = try #require(RecurrenceEngine(record: floss, today: Day.wed).version(on: Day.wed))
        #expect(RuleEdit.version(for: Self.draft(from: current, on: Day.wed), record: floss, today: Day.wed) == nil)
        let changed = Self.draft(from: current, on: Day.wed, pattern: .days(every: 2, start: Day.mon))
        #expect(RuleEdit.version(for: changed, record: floss, today: Day.wed)?.slotMap == nil)
    }

    @Test("Moving a habit to another slot keeps its streak (DM-28)")
    func habitKeepsStreak() throws {
        let floss = TodayTests.daily("floss", "Floss", slot: SlotFixture.evening, policy: .markMissed, [
            act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.mon),
            act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.tue),
        ])
        let (draft, moved) = try Self.edit(floss, on: Day.wed, slots: [SlotFixture.morning])
        #expect(draft.slotMap == [SlotFixture.evening: SlotFixture.morning])
        let engine = RecurrenceEngine(record: moved, today: Day.wed)
        #expect(engine.streak(for: .profile(Person.bob)) == 2)
        #expect(engine.state(of: Self.lane("floss", SlotFixture.morning))?.resolution == .open)
    }

    @Test("A carried item keeps its backlog when moved")
    func backlogFollows() throws {
        let (draft, moved) = try Self.edit(PresetWarningSnoozeTests.plants([]), on: Day.wed, slots: [SlotFixture.evening])
        #expect(draft.slotMap == [SlotFixture.anytime: SlotFixture.evening])
        let state = RecurrenceEngine(record: moved, today: Day.wed).state(of: Self.lane("plants", SlotFixture.evening))
        #expect(state?.overdueSince == Day.mon)
    }

    @Test("A floating task keeps its clock when moved")
    func floatingClockFollows() throws {
        let sheets = TaskRecord(
            task: personalTask("sheets", "Change sheets"),
            versions: [version("sheets", from: Day.prevMon, anchor: .floating, .days(every: 7, start: Day.prevMon),
                               slots: [SlotFixture.anytime], policy: .carryOver, seed: Day.prevMon)],
            actions: [act(.complete, "sheets", slot: SlotFixture.anytime, occurrence: Day.prevMon, actedOn: Day.mon)]
        )
        let (_, moved) = try Self.edit(sheets, on: Day.wed, slots: [SlotFixture.morning])
        let lane = Self.lane("sheets", SlotFixture.morning)
        #expect(RecurrenceEngine(record: moved, today: Day.wed).state(of: lane) == nil)
        #expect(RecurrenceEngine(record: moved, today: Day.nextMon).state(of: lane)?.resolution == .open)
    }

    @Test("A done undated to-do stays done when moved (DM-25)")
    func todoStaysDone() throws {
        let passport = TaskRecord(
            task: personalTask("passport", "Renew passport"),
            versions: [version("passport", from: Day.mon, .once(date: nil), slots: [SlotFixture.anytime], policy: .carryOver)],
            actions: [act(.complete, "passport", slot: SlotFixture.anytime, occurrence: Day.mon, actedOn: Day.tue)]
        )
        let (_, moved) = try Self.edit(passport, on: Day.wed, slots: [SlotFixture.evening])
        #expect(RecurrenceEngine(record: moved, today: Day.wed).state(of: Self.lane("passport", SlotFixture.evening)) == nil)
        // Without the remap it would be a new lane, due again.
        var unmapped = try #require(RuleEdit.version(
            for: Self.draft(from: passport.versions[0], on: Day.wed, slots: [SlotFixture.evening]), record: passport, today: Day.wed))
        unmapped.slotMap = nil
        let reopened = RecurrenceEngine(record: Self.saving(unmapped, to: passport), today: Day.wed)
        #expect(reopened.state(of: Self.lane("passport", SlotFixture.evening))?.resolution == .open)
    }

    @Test("Adding or removing a slot, or changing several, starts or ends lanes (E3)")
    func notAMove() throws {
        let floss = TodayTests.daily("floss", "Floss", slot: SlotFixture.evening, policy: .markMissed)
        let current = floss.versions[0]
        let added = RuleEdit.version(for: Self.draft(from: current, on: Day.wed, slots: [SlotFixture.morning, SlotFixture.evening]),
                                     record: floss, today: Day.wed)
        #expect(added != nil && added?.slotMap == nil)

        let two = TodayTests.daily("two", "Two", slot: SlotFixture.morning)
        var both = two
        both.versions = [version("two", from: Day.mon, .days(every: 1, start: Day.mon), slots: [SlotFixture.morning, SlotFixture.evening], policy: .vanish)]
        let swapped = RuleEdit.version(for: Self.draft(from: both.versions[0], on: Day.wed, slots: [SlotFixture.afternoon, SlotFixture.anytime]),
                                       record: both, today: Day.wed)
        #expect(swapped?.slotMap == nil)
        let one = RuleEdit.version(for: Self.draft(from: both.versions[0], on: Day.wed, slots: [SlotFixture.morning, SlotFixture.afternoon]),
                                   record: both, today: Day.wed)
        #expect(one?.slotMap == [SlotFixture.evening: SlotFixture.afternoon])
    }

    @Test("Two moves on one day compose, and moving back leaves no map")
    func sameDayMovesCompose() throws {
        let floss = TodayTests.daily("floss", "Floss", slot: SlotFixture.evening, policy: .markMissed, [
            act(.complete, "floss", slot: SlotFixture.evening, occurrence: Day.tue),
        ])
        let (_, first) = try Self.edit(floss, on: Day.wed, slots: [SlotFixture.morning])
        let (second, twice) = try Self.edit(first, on: Day.wed, slots: [SlotFixture.afternoon])
        #expect(second.slotMap == [SlotFixture.evening: SlotFixture.afternoon])
        #expect(twice.versions.count == 2)
        #expect(RecurrenceEngine(record: twice, today: Day.wed).streak(for: .profile(Person.bob)) == 1)
        let (back, _) = try Self.edit(twice, on: Day.wed, slots: [SlotFixture.evening])
        #expect(back.slotMap == nil)
    }

    @Test("A task created today and ticked stays done when moved the same day")
    func createdToday() throws {
        let stretch = TaskRecord(
            task: personalTask("stretch", "Stretch"),
            versions: [version("stretch", from: Day.wed, .days(every: 1, start: Day.wed), slots: [SlotFixture.morning], policy: .vanish)],
            actions: [act(.complete, "stretch", slot: SlotFixture.morning, occurrence: Day.wed)]
        )
        let (draft, moved) = try Self.edit(stretch, on: Day.wed, slots: [SlotFixture.evening])
        #expect(draft.slotMap == [SlotFixture.morning: SlotFixture.evening])
        #expect(RecurrenceEngine(record: moved, today: Day.wed).state(of: Self.lane("stretch", SlotFixture.evening))?.resolution == .done)
        let (again, _) = try Self.edit(moved, on: Day.wed, slots: [SlotFixture.afternoon])
        #expect(again.slotMap == [SlotFixture.morning: SlotFixture.afternoon])
    }
}
