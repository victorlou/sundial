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
}
