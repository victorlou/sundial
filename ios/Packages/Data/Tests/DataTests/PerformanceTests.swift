@testable import Data
import Domain
import Foundation
import Testing

/// Architecture §4.1 and §7: the Today query with 5 years of actions at family scale (ADR-002: about 60 tasks,
/// 10–20k actions a year). Today is re-read on every change, off the main thread, so it must stay fast as history grows.
@Suite struct PerformanceTests {
    /// Measured on an M-series Mac (2026-12-05) at about 35 ms: 33 ms for the query, 2 ms for the build. The history
    /// is deliberately heavy (1,100–1,400 actions per task, a fifth of them snoozes). The limit leaves room for a
    /// slower CI runner. A query that scans the whole history took 700 ms on the same Mac.
    static let limit: Duration = .milliseconds(150)

    @Test func todayStaysFastWithFiveYearsOfHistory() async throws {
        try await Fixture.with { f in
            var rng = SeededRandom(seed: 2026)
            let history = RandomHistory(me: f.me, household: f.home.household.id, slots: f.slots.map(\.id), start: Week.mon - 5 * 365)
            let records = try history.tasks(count: 60, actions: 1100...1400, span: 5 * 365, using: &rng)
            try await f.store.insert(records)
            let actions = try await f.store.count("occurrence_actions")
            #expect(actions > 70_000)

            let clock = ContinuousClock()
            var durations: [Duration] = []
            for _ in 0..<5 {
                durations.append(try await clock.measure {
                    let inputs = try await f.store.db.readTransaction { tx in
                        try TodayQuery.read(tx, viewer: f.me, household: f.home.household.id, date: Week.mon)
                    }
                    _ = TodayBuilder.build(viewer: f.me, date: Week.mon, tasks: inputs.tasks, slots: inputs.slots, openMembers: inputs.openMembers)
                })
            }
            let median = durations.sorted()[durations.count / 2]
            print("Today with \(actions) actions: median \(median), runs \(durations)")
            #expect(median < Self.limit)
        }
    }

    /// The Tasks list reads each task's whole history and works out every stat (architecture §4.1). It's read only
    /// while the list is on screen, off the main thread, and each change to the data reads it again. Measured on an
    /// M-series Mac (2026-12-11) at about 450 ms with the same 75,000 actions: 400 ms for the query, 50 ms for the
    /// stats. The limit leaves room for a slower CI runner.
    static let listLimit: Duration = .milliseconds(2000)

    @Test func theTasksListWithFiveYearsOfHistory() async throws {
        try await Fixture.with { f in
            var rng = SeededRandom(seed: 2026)
            let history = RandomHistory(me: f.me, household: f.home.household.id, slots: f.slots.map(\.id), start: Week.mon - 5 * 365)
            try await f.store.insert(try history.tasks(count: 60, actions: 1100...1400, span: 5 * 365, using: &rng))

            let clock = ContinuousClock()
            var reads: [Duration] = []
            var stats: [Duration] = []
            for _ in 0..<3 {
                var records: [TaskRecord] = []
                reads.append(try await clock.measure {
                    records = try await f.store.db.readTransaction { tx in
                        try TaskListQuery.read(tx, viewer: f.me, household: f.home.household.id)
                    }
                })
                stats.append(clock.measure {
                    for record in records {
                        _ = RecurrenceEngine(record: record, today: Week.mon).stat(for: .profile(f.me))
                    }
                })
            }
            let read = reads.sorted()[1]
            let stat = stats.sorted()[1]
            print("Tasks list: read median \(read), stats median \(stat), runs \(reads) \(stats)")
            #expect(read + stat < Self.listLimit)
        }
    }
}
