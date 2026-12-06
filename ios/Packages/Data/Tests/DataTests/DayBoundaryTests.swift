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

/// Architecture §4.1: the logical date as a stream, and when the next day starts.
@Suite struct LogicalDateStreamTests {
    let london = TimeZone(identifier: "Europe/London")!
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        MovableClock.instant(year, month, day, hour, minute, in: TimeZone(identifier: "UTC")!)
    }

    @Test("The next day start, on an ordinary day and with day starts around midnight", arguments: [
        // (London wall time now, day start, the expected boundary in UTC). London is UTC+1 until Oct 25.
        (MovableClock.instant(2026, 9, 28, 22, 0, in: TimeZone(identifier: "Europe/London")!), 300, (2026, 9, 29, 4, 0)),
        (MovableClock.instant(2026, 9, 28, 22, 0, in: TimeZone(identifier: "Europe/London")!), 0, (2026, 9, 28, 23, 0)),
        (MovableClock.instant(2026, 9, 28, 22, 0, in: TimeZone(identifier: "Europe/London")!), 1380, (2026, 9, 28, 22, 0)),
        // Strictly after: at the boundary itself, the next one is a day later.
        (MovableClock.instant(2026, 9, 29, 5, 0, in: TimeZone(identifier: "Europe/London")!), 300, (2026, 9, 30, 4, 0)),
    ])
    func nextBoundary(now: Date, dayStart: Int, expected: (Int, Int, Int, Int, Int)) {
        let boundary = DayBoundary.nextBoundary(after: now, dayStart: dayStart, timeZone: london)
        #expect(boundary == utc(expected.0, expected.1, expected.2, expected.3, expected.4))
    }

    @Test("Across DST in London: a skipped day start comes when the clocks go forward, a repeated one the first time")
    func nextBoundaryAcrossDST() {
        // Sun 2027-03-28: 01:00 GMT becomes 02:00 BST, so 01:30 never happens. The day starts at the jump.
        let spring = DayBoundary.nextBoundary(after: utc(2027, 3, 27, 12, 0), dayStart: 90, timeZone: london)
        #expect(spring == utc(2027, 3, 28, 1, 0))
        // And 05:00 that day is BST already.
        #expect(DayBoundary.nextBoundary(after: utc(2027, 3, 27, 12, 0), dayStart: 300, timeZone: london) == utc(2027, 3, 28, 4, 0))
        // Sun 2026-10-25: 02:00 BST becomes 01:00 GMT, so 01:30 happens twice. The first is 00:30 UTC.
        let autumn = DayBoundary.nextBoundary(after: utc(2026, 10, 24, 12, 0), dayStart: 90, timeZone: london)
        #expect(autumn == utc(2026, 10, 25, 0, 30))
        // After the first 01:30, the next is the following night's, not the repeat.
        #expect(DayBoundary.nextBoundary(after: autumn, dayStart: 90, timeZone: london) == utc(2026, 10, 26, 1, 30))
        // And 05:00 that day is GMT.
        #expect(DayBoundary.nextBoundary(after: utc(2026, 10, 24, 12, 0), dayStart: 300, timeZone: london) == utc(2026, 10, 25, 5, 0))
    }

    @Test("Emits at the day start, on a time zone change, and on a day start edit; only when the date changes")
    func stream() async throws {
        let clock = MovableClock(MovableClock.instant(2026, 9, 29, 4, 30, in: london), london)
        try await TestStore.with(clock: .movable(clock)) { store async throws in
            let me = try await store.home.bootstrap().profile.id
            var dates = store.dayBoundary.observeLogicalDate(for: me).makeAsyncIterator()
            #expect(try await dates.next() == Week.mon)

            // The day start passes.
            let tuesday = MovableClock.instant(2026, 9, 29, 5, 0, in: london)
            try await clock.waitForSleeper(until: tuesday)
            clock.set(tuesday, london)
            #expect(try await dates.next() == Week.tue)

            // Flying to Tokyo: 23:30 Tue in London is 07:30 Wed there.
            try await clock.waitForSleeper(until: MovableClock.instant(2026, 9, 30, 5, 0, in: london))
            clock.set(MovableClock.instant(2026, 9, 30, 7, 30, in: tokyo), tokyo, announce: true)
            #expect(try await dates.next() == Week.wed)

            // A clock change that leaves the date as it was emits nothing; the day start moving earlier does.
            try await clock.waitForSleeper(until: MovableClock.instant(2026, 10, 1, 5, 0, in: tokyo))
            clock.set(MovableClock.instant(2026, 10, 1, 3, 0, in: tokyo), tokyo, announce: true)
            try await clock.waitForSleeper(until: MovableClock.instant(2026, 10, 1, 5, 0, in: tokyo))
            try await store.home.setDayStart(120, for: me)
            #expect(try await dates.next() == Week.thu)
        }
    }
}
