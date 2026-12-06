@testable import Data
import Domain
import Foundation
import Testing

@Suite struct DayBoundaryTests {
    let london = TimeZone(identifier: "Europe/London")!
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

    func profile(_ dayStart: Int = 300) -> Profile {
        Profile(id: "8a1f0c3e-2b4d-4f6a-9c8e-1d2f3a4b5c6d", displayName: "Bob", dayStartMinutes: dayStart)
    }

    /// E5: before the day start, it's still yesterday.
    @Test func theDayStartsAtTheProfilesDayStart() async throws {
        let clock = MovableClock(MovableClock.instant(2026, 9, 29, 4, 30, in: london), london)
        try await TestStore.with(clock: .movable(clock)) { store async throws in
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.mon)
            clock.set(MovableClock.instant(2026, 9, 29, 5, 0, in: london), london)
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.tue)
        }
    }

    /// E5: Tokyo → LA across the date line. The rule gives Tue, but Today stays Wed, also after a relaunch (DM-20).
    @Test func neverGoesBackwardsEvenAfterARelaunch() async throws {
        let clock = MovableClock(MovableClock.instant(2026, 9, 30, 8, 0, in: tokyo), tokyo)
        try await TestStore.with(clock: .movable(clock)) { store async throws in
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.wed)
            clock.set(MovableClock.instant(2026, 9, 29, 23, 30, in: losAngeles), losAngeles)
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.wed)

            let relaunched = try await store.reopened()
            #expect(try await relaunched.dayBoundary.logicalDate(for: profile()) == Week.wed)
            // Wed lasts until 05:00 Thu in LA.
            clock.set(MovableClock.instant(2026, 10, 1, 5, 0, in: losAngeles), losAngeles)
            #expect(try await relaunched.dayBoundary.logicalDate(for: profile()) == Week.thu)
            try await relaunched.db.close()
        }
    }

    /// E5: moving the day start later doesn't take Today back; earlier moves it forward.
    @Test func changingTheDayStart() async throws {
        let clock = MovableClock(MovableClock.instant(2026, 9, 29, 3, 0, in: london), london)
        try await TestStore.with(clock: .movable(clock)) { store async throws in
            #expect(try await store.dayBoundary.logicalDate(for: profile(300)) == Week.mon)
            #expect(try await store.dayBoundary.logicalDate(for: profile(120)) == Week.tue)
            #expect(try await store.dayBoundary.logicalDate(for: profile(300)) == Week.tue)
        }
    }

    @Test func eachProfileKeepsItsOwnDate() async throws {
        let clock = MovableClock(MovableClock.instant(2026, 9, 30, 8, 0, in: tokyo), tokyo)
        try await TestStore.with(clock: .movable(clock)) { store async throws in
            let other = Profile(id: "11111111-2222-4333-8444-555555555555", displayName: "Alice")
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.wed)
            clock.set(MovableClock.instant(2026, 9, 29, 23, 30, in: losAngeles), losAngeles)
            #expect(try await store.dayBoundary.logicalDate(for: other) == Week.tue)
            #expect(try await store.dayBoundary.logicalDate(for: profile()) == Week.wed)
        }
    }
}
