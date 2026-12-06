@testable import Data
import Domain
import Foundation
import Testing

@Suite struct PatternColumnTests {
    static let patterns: [Pattern] = [
        .once(date: nil),
        .once(date: Week.fri),
        .days(every: 3, start: Week.mon),
        .weeks(every: 2, on: [.thursday, .monday, .sunday], start: Week.mon),
        .weeks(every: 1, on: [], start: Week.mon),
        .months(every: 1, on: .day(31), start: Week.mon),
        .months(every: 3, on: .weekday(.last, .saturday), start: Week.mon),
        .months(every: 2, on: nil, start: Week.mon),
    ]

    @Test(arguments: patterns) func roundTrips(_ pattern: Pattern) throws {
        let text = Stored.json(PatternJSON(pattern))
        #expect(try Stored.json(PatternJSON.self, text, "pattern").pattern() == pattern)
    }

    /// DM-27's stored shape is a contract with the server, so it's pinned here.
    @Test func storedShape() {
        #expect(Stored.json(PatternJSON(.weeks(every: 1, on: [.thursday, .monday], start: Week.mon)))
            == #"{"every":1,"kind":"weeks","start":"2026-09-28","weekdays":["mon","thu"]}"#)
        #expect(Stored.json(PatternJSON(.months(every: 1, on: .weekday(.first, .saturday), start: Week.mon)))
            == #"{"every":1,"kind":"months","ordinal":"first","start":"2026-09-28","weekday":"sat"}"#)
        #expect(Stored.json(PatternJSON(.once(date: nil))) == #"{"kind":"once"}"#)
        #expect(AssignmentColumns.encode(.anyOf(["a", "b"])) == ("any_of", #"["a","b"]"#))
        #expect(AssignmentColumns.encode(.personal) == ("personal", nil))
    }

    @Test func unknownKindsAreUnreadable() {
        #expect(throws: DecodingFailure.self) { try PatternJSON(kind: "yearly").pattern() }
        #expect(throws: DecodingFailure.self) { try AssignmentColumns.decode(kind: "rotation", profileIds: "[]") }
    }
}

extension PatternJSON {
    init(kind: String) {
        self.init(.once(date: nil))
        self.kind = kind
    }
}

/// A store with the household of one and helpers for its tasks.
struct Fixture {
    let store: TestStore
    let home: Home
    let slots: [Slot]

    static func with<T>(clock: DeviceClock = .fixed(), _ body: (Fixture) async throws -> T) async throws -> T {
        try await TestStore.with(clock: clock) { store in
            let home = try await store.home.bootstrap()
            let slots = try await store.home.observeSlots(household: home.household.id).first()
            return try await body(Fixture(store: store, home: home, slots: slots))
        }
    }

    var me: ProfileID { home.profile.id }
    var morning: SlotID { slots[0].id }
    var afternoon: SlotID { slots[1].id }
    var evening: SlotID { slots[2].id }
    var anytime: SlotID { slots[3].id }

    @discardableResult
    func task(
        _ title: String, _ preset: Preset, _ pattern: Pattern, slots: [SlotID]? = nil, from: LogicalDate = Week.mon,
        seed: LogicalDate? = nil
    ) async throws -> TaskID {
        try await store.tasks.createTask(
            TaskDraft(scope: .personal(me), title: title, createdByProfileId: me),
            firstVersion: RuleDraft(
                effectiveFrom: from, anchor: preset.anchor, pattern: pattern, slotIds: slots ?? [evening], missPolicy: preset.missPolicy,
                assignment: .personal, floatingSeed: preset.anchor == .floating ? (seed ?? from) : nil
            ),
            today: from
        )
    }

    @discardableResult
    func act(_ kind: ActionKind, _ task: TaskID, slot: SlotID? = nil, on occurrence: LogicalDate, actedOn: LogicalDate? = nil,
             snoozeUntil: LogicalDate? = nil, today: LogicalDate? = nil) async throws -> ActionID {
        try await store.tasks.record(
            ActionDraft(
                taskId: task, kind: kind, slotId: slot ?? evening, assigneeProfileId: me, occurrenceDate: occurrence,
                actedOn: actedOn ?? occurrence, actorProfileId: me, snoozeUntil: snoozeUntil
            ),
            today: today ?? actedOn ?? occurrence
        )
    }

    func today(_ date: LogicalDate) async throws -> [TodaySection] {
        let inputs = try await store.tasks.observeTodayInputs(viewer: me, household: home.household.id, date: date).first()
        return TodayBuilder.build(viewer: me, date: date, tasks: inputs.tasks, slots: inputs.slots, openMembers: inputs.openMembers)
    }

    func items(_ date: LogicalDate) async throws -> [TodayItem] {
        try await today(date).flatMap(\.items)
    }
}

@Suite struct TaskTests {
    @Test func versionsRoundTripThroughTheDatabase() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon), slots: [f.morning, f.evening])
            var expected = try #require(try await f.store.tasks.record(of: floss)).versions
            for (offset, pattern) in PatternColumnTests.patterns.enumerated() where pattern != .weeks(every: 1, on: [], start: Week.mon) {
                let date = Week.tue + offset
                let isFloating = pattern == .months(every: 2, on: nil, start: Week.mon)
                let rule = RuleDraft(
                    effectiveFrom: date, anchor: isFloating ? .floating : .fixed, pattern: pattern,
                    slotIds: isFloating ? [f.anytime] : [f.evening, f.morning], slotMap: offset == 1 ? [f.morning: f.afternoon] : nil,
                    missPolicy: isFloating ? .carryOver : .vanish, assignment: .personal, floatingSeed: isFloating ? date : nil
                )
                let id = try await f.store.tasks.saveVersion(rule, for: floss, today: date)
                expected.append(RuleVersion(
                    id: id, taskId: floss, effectiveFrom: date, anchor: rule.anchor, pattern: pattern, slotIds: rule.slotIds,
                    slotMap: rule.slotMap, missPolicy: rule.missPolicy, assignment: .personal, floatingSeed: rule.floatingSeed
                ))
            }
            let record = try #require(try await f.store.tasks.record(of: floss))
            #expect(record.versions == expected)
            #expect(record.task.title == "Floss" && record.task.scope == .personal(f.me) && record.task.notes == nil)
        }
    }

    @Test func householdTasksKeepTheirAssignment() async throws {
        try await Fixture.with { f in
            let household = f.home.household.id
            let dishes = try await f.store.tasks.createTask(
                TaskDraft(scope: .household(household), title: "Empty dishwasher", icon: "dishwasher", points: 2, createdByProfileId: f.me),
                firstVersion: RuleDraft(
                    effectiveFrom: Week.mon, anchor: .fixed, pattern: .days(every: 1, start: Week.mon), slotIds: [f.anytime],
                    missPolicy: .carryOver, assignment: .anyOf([f.me, "carol"])
                ),
                today: Week.mon
            )
            let record = try #require(try await f.store.tasks.record(of: dishes))
            #expect(record.task.scope == .household(household))
            #expect(record.task.icon == "dishwasher" && record.task.points == 2)
            #expect(record.versions.map(\.assignment) == [.anyOf([f.me, "carol"])])
            let scope = try await f.store.db.get(
                sql: "SELECT household_id FROM rule_versions WHERE task_id = ?", parameters: [dishes.rawValue]
            ) { $0.getStringOptional(index: 0) }
            #expect(scope == household.rawValue)
        }
    }

    @Test func titlesAreTrimmedAndCantBeBlank() async throws {
        try await Fixture.with { f in
            await #expect(throws: RepositoryError.emptyName) { try await f.task("  ", .habit, .days(every: 1, start: Week.mon)) }
            let floss = try await f.task(" Floss ", .habit, .days(every: 1, start: Week.mon))
            var task = try #require(try await f.store.tasks.record(of: floss)).task
            #expect(task.title == "Floss")
            task.title = "\n"
            await #expect(throws: RepositoryError.emptyName) { try await f.store.tasks.updateTask(task) }
            task.title = "Floss daily "
            try await f.store.tasks.updateTask(task)
            #expect(try await f.store.tasks.record(of: floss)?.task.title == "Floss daily")
        }
    }

    @Test func invalidRulesAreRefused() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            let past = RuleDraft(
                effectiveFrom: Week.mon, anchor: .fixed, pattern: .days(every: 1, start: Week.mon), slotIds: [f.evening],
                missPolicy: .markMissed, assignment: .personal
            )
            await #expect(throws: RepositoryError.invalidRule([.effectiveFromInPast])) {
                try await f.store.tasks.saveVersion(past, for: floss, today: Week.wed)
            }
            await #expect(throws: RepositoryError.notFound) { try await f.store.tasks.saveVersion(past, for: "missing", today: Week.mon) }
        }
    }

    /// C5, the local half: a second save on the same date updates the same row, and the update queues only the
    /// column that changed, so another device's edit to a different column survives the merge.
    @Test func sameDaySaveUpdatesOneRowColumnByColumn() async throws {
        try await Fixture.with { f in
            let plants = try await f.task("Water plants", .routineChore, .weeks(every: 1, on: [.monday, .thursday], start: Week.mon))
            let rule = RuleDraft(
                effectiveFrom: Week.wed, anchor: .fixed, pattern: .weeks(every: 1, on: [.tuesday, .friday], start: Week.mon),
                slotIds: [f.evening], missPolicy: .carryOver, assignment: .personal
            )
            let first = try await f.store.tasks.saveVersion(rule, for: plants, today: Week.wed)
            var changed = rule
            changed.slotIds = [f.morning]
            let second = try await f.store.tasks.saveVersion(changed, for: plants, today: Week.wed)
            #expect(first == second)
            #expect(try await f.store.count("rule_versions", where: "task_id = '\(plants.rawValue)'") == 2)

            let last = try #require(try await f.store.queuedOperations().last)
            #expect(last.table == "rule_versions" && last.op == "PATCH")
            #expect(Set(last.data.keys) == ["slot_ids"])
        }
    }

    @Test func archivedTasksLeaveTodayAndKeepTheirHistory() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            try await f.act(.complete, floss, on: Week.mon)
            try await f.store.tasks.archiveTask(floss)
            #expect(try await f.items(Week.tue).isEmpty)
            let tasks = try await f.store.tasks.observeTasks(viewer: f.me, household: f.home.household.id).first()
            #expect(tasks.map(\.isArchived) == [true])
            #expect(try await f.store.tasks.record(of: floss)?.actions.count == 1)
        }
    }

    @Test func aTaskWithAnUnreadableVersionIsLeftOut() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            let yearly = try await f.task("Renew passport", .toDo, .once(date: nil))
            // A version written by a newer build, with a pattern this build doesn't know.
            try await f.store.db.execute(
                sql: "UPDATE rule_versions SET pattern = ? WHERE task_id = ?", parameters: [#"{"kind":"yearly"}"#, yearly.rawValue]
            )
            #expect(try await f.items(Week.mon).map(\.task.id) == [floss])
            #expect(try await f.store.tasks.record(of: yearly) == nil)
        }
    }
}

@Suite struct ActionTests {
    @Test func actionsCarryTheirTaskScopeAndAuditFields() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            let tick = try await f.act(.complete, floss, on: Week.tue)
            let row = try await f.store.db.get(
                sql: "SELECT owner_profile_id, household_id, occurred_at, tz_id, received_at FROM occurrence_actions WHERE id = ?",
                parameters: [tick.rawValue]
            ) { c in [c.getStringOptional(index: 0), c.getStringOptional(index: 1), c.getStringOptional(index: 2), c.getStringOptional(index: 3), c.getStringOptional(index: 4)] }
            #expect(row[0] == f.me.rawValue && row[1] == nil)
            #expect(row[2]?.hasSuffix("Z") == true)
            #expect(row[3] == "Europe/London")
            #expect(row[4] == nil) // set by the server, from P2
        }
    }

    /// E6 and C4.
    @Test func untickReopensAndASecondRevokeChangesNothing() async throws {
        let clock = MovableClock(Date(timeIntervalSince1970: 1_790_000_000), TimeZone(identifier: "Europe/London")!)
        try await Fixture.with(clock: .movable(clock)) { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            let tick = try await f.act(.complete, floss, on: Week.wed)
            #expect(try await f.items(Week.wed).map(\.resolution) == [.done])

            try await f.store.tasks.revoke(tick, by: f.me)
            #expect(try await f.items(Week.wed).map(\.resolution) == [.open])
            let revokedAt = { try await f.store.db.get(sql: "SELECT revoked_at FROM occurrence_actions WHERE id = ?", parameters: [tick.rawValue]) { $0.getStringOptional(index: 0) } }
            let first = try await revokedAt()

            clock.set(clock.now.addingTimeInterval(60), clock.timeZone)
            try await f.store.tasks.revoke(tick, by: f.me)
            #expect(try await revokedAt() == first)
            await #expect(throws: RepositoryError.notFound) { try await f.store.tasks.revoke("missing", by: f.me) }
        }
    }

    @Test func actionsAreCheckedBeforeTheyAreWritten() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            // DM-07: more than 7 days back.
            await #expect(throws: RepositoryError.invalidAction([.outsideBackfillWindow])) {
                try await f.act(.complete, floss, on: Week.mon, today: Week.mon + 8)
            }
            // DM-05: no snooze on a markMissed lane.
            await #expect(throws: RepositoryError.invalidAction([.snoozeNotAllowed])) {
                try await f.act(.snooze, floss, on: Week.mon, snoozeUntil: Week.wed)
            }
            await #expect(throws: RepositoryError.invalidAction([.inFuture])) {
                try await f.act(.complete, floss, on: Week.tue, today: Week.mon)
            }
            #expect(try await f.store.count("occurrence_actions") == 0)
        }
    }

    @Test func todayIsObservedAndUpdatesOnEveryWrite() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            var iterator = f.store.tasks.observeTodayInputs(viewer: f.me, household: f.home.household.id, date: Week.wed).makeAsyncIterator()
            let before = try #require(try await iterator.next())
            #expect(before.tasks.first?.actions.isEmpty == true)
            #expect(before.openMembers == [f.me])

            try await f.act(.complete, floss, on: Week.wed)
            let after = try #require(try await iterator.next())
            #expect(after.tasks.first?.actions.map(\.kind) == [.complete])
        }
    }
}

/// Every write P1 makes queues a PUT or a PATCH, never a DELETE (ADR-011, architecture §4.2), and is still
/// queued for P2's first `connect()` (ADR-014).
@Suite struct UploadQueueTests {
    @Test func writesQueueOnlyPutsAndPatches() async throws {
        try await Fixture.with { f in
            let household = f.home.household.id
            let bedtime = try await f.store.home.addSlot(named: "Bedtime", household: household)
            try await f.store.home.renameSlot(bedtime, to: "Night")
            try await f.store.home.archiveSlot(bedtime)
            try await f.store.home.setDayStart(240, for: f.me)
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            var task = try #require(try await f.store.tasks.record(of: floss)).task
            task.title = "Floss teeth"
            try await f.store.tasks.updateTask(task)
            let tick = try await f.act(.complete, floss, on: Week.mon)
            try await f.store.tasks.revoke(tick, by: f.me)
            try await f.store.tasks.archiveTask(floss)

            let queue = try await f.store.queuedOperations()
            #expect(Set(queue.map(\.op)) == ["PUT", "PATCH"])
            #expect(Set(queue.map(\.table)).isSuperset(of: ["profiles", "households", "memberships", "slots", "tasks", "rule_versions", "occurrence_actions"]))
            #expect(!queue.contains { $0.table == "device_logical_dates" }) // local-only
        }
    }
}
