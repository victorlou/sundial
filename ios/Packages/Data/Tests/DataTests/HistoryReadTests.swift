@testable import Data
import Domain
import Foundation
import Testing

/// The reads behind the Tasks list and a task's detail (design §6, architecture §4.1).
@Suite struct HistoryReadTests {
    /// A clock that moves on a second each time it's read, so actions get distinct `occurredAt` instants.
    static func ticking() -> DeviceClock {
        let reads = Counter()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        return DeviceClock(now: { start.addingTimeInterval(Double(reads.next())) }, timeZone: { TimeZone(identifier: "Europe/London")! })
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
    }

    @Test func aTaskIsObservedWithItsWholeHistoryInTheOrderItWasMade() async throws {
        try await Fixture.with(clock: Self.ticking()) { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            var records = f.store.tasks.observeRecord(of: floss).makeAsyncIterator()
            #expect(try await records.next()??.actions.isEmpty == true)

            let wed = try await f.act(.complete, floss, on: Week.wed)
            // A backfill made after Wednesday's tick, for an earlier day.
            let mon = try await f.act(.complete, floss, on: Week.mon, today: Week.wed)
            try await f.store.tasks.revoke(wed, by: f.me)

            var latest = try #require(try await records.next() ?? nil)
            while latest.actions.count < 2 || !latest.actions.contains(where: \.isRevoked) {
                latest = try #require(try await records.next() ?? nil)
            }
            #expect(latest.actions.map(\.id) == [wed, mon])
            #expect(latest.actions.map(\.isRevoked) == [true, false])
            #expect(latest.recentActions(limit: 5).map(\.id) == [wed, mon])
        }
    }

    @Test func theListHasEveryVisibleTaskWithItsCompletionsAndSkips() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            let sheets = try await f.task("Change sheets", .everySoOften, .days(every: 7, start: Week.mon), slots: [f.anytime])
            let old = try await f.task("Archived thing", .niceToDo, .days(every: 1, start: Week.mon))
            try await f.store.tasks.archiveTask(old)

            try await f.act(.complete, floss, on: Week.mon)
            let undone = try await f.act(.complete, floss, on: Week.tue)
            try await f.store.tasks.revoke(undone, by: f.me)
            try await f.act(.skip, floss, on: Week.wed)
            try await f.act(.snooze, sheets, slot: f.anytime, on: Week.mon, snoozeUntil: Week.wed)

            // Someone else's personal task stays out.
            let stranger: ProfileID = "00000000-0000-4000-8000-000000000099"
            try await f.store.insert([TaskRecord(
                task: TaskDefinition(id: TaskID(rawValue: Stored.newID()), scope: .personal(stranger), title: "Not mine", createdByProfileId: stranger),
                versions: [], actions: []
            )])

            let records = try await f.store.tasks.observeTaskRecords(viewer: f.me, household: f.home.household.id).first()
            #expect(records.map(\.task.title) == ["Archived thing", "Change sheets", "Floss"])
            #expect(records[0].task.isArchived)
            #expect(records[1].actions.isEmpty)
            #expect(records[2].actions.map(\.occurrenceDate).sorted() == [Week.mon, Week.wed])
            #expect(records.allSatisfy { !$0.versions.isEmpty })
        }
    }

    @Test func theListIsReadAgainAfterEveryWrite() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            var lists = f.store.tasks.observeTaskRecords(viewer: f.me, household: f.home.household.id).makeAsyncIterator()
            #expect(try await lists.next()?.first?.actions.isEmpty == true)
            try await f.act(.complete, floss, on: Week.mon)
            #expect(try await lists.next()?.first?.actions.count == 1)
        }
    }
}
