@testable import Data
import Domain
import Foundation
import Testing

@Suite struct TodayQueryTests {
    /// Architecture §4.1: the Today query never loads the full history. Whatever the history, Today built from
    /// the windowed actions must equal Today built from every action.
    @Test(arguments: 1...12) func windowedQueryGivesTheSameTodayAsTheFullHistory(seed: UInt64) async throws {
        try await Fixture.with { f in
            var rng = SeededRandom(seed: seed)
            let history = RandomHistory(me: f.me, household: f.home.household.id, slots: f.slots.map(\.id), start: Week.mon)
            let records = try history.tasks(count: 30, actions: 0...60, span: 200, using: &rng)
            try await f.store.insert(records)

            var compared = 0
            for offset in [3, 20, 45, 75, 100, 130, 160, 200, 215] {
                let date = Week.mon + offset
                let windowed = try await f.store.tasks.observeTodayInputs(viewer: f.me, household: f.home.household.id, date: date).first()
                var full: [TaskRecord] = []
                for record in records where !record.task.isArchived {
                    full.append(try #require(try await f.store.tasks.record(of: record.task.id)))
                }
                #expect(windowed.tasks.count == full.count)
                #expect(windowed.tasks.map(\.actions.count).reduce(0, +) <= full.map(\.actions.count).reduce(0, +))

                let fromWindow = TodayBuilder.build(viewer: f.me, date: date, tasks: windowed.tasks, slots: windowed.slots, openMembers: windowed.openMembers)
                let fromFull = TodayBuilder.build(viewer: f.me, date: date, tasks: full, slots: windowed.slots, openMembers: windowed.openMembers)
                #expect(fromWindow == fromFull, "seed \(seed), \(date)")
                compared += fromFull.flatMap(\.items).count
            }
            #expect(compared > 0)
        }
    }

    /// Domain model E1, written and read through the repositories.
    @Test func e1MissedDays() async throws {
        try await Fixture.with { f in
            let floss = try await f.task("Floss", .habit, .days(every: 1, start: Week.mon))
            try await f.task("Water plants", .routineChore, .weeks(every: 1, on: [.monday, .thursday], start: Week.mon))
            try await f.task("Stretch", .niceToDo, .days(every: 1, start: Week.mon))
            try await f.act(.complete, floss, on: Week.mon)

            let wed = try await f.items(Week.wed)
            #expect(wed.map(\.task.title) == ["Water plants", "Floss", "Stretch"]) // most severe first (DM-26)
            let plants = try #require(wed.first)
            #expect(plants.overdueSince == Week.mon && plants.daysOverdue == 2 && plants.warning == .strong)

            let record = try #require(try await f.store.tasks.record(of: floss))
            let engine = RecurrenceEngine(record: record, today: Week.wed)
            #expect(engine.status(of: engine.lanes()[0], on: Week.tue) == .missed)
            #expect(engine.streak(for: .profile(f.me)) == 0)
        }
    }

    /// Domain model E6, through the repositories.
    @Test func e6Undo() async throws {
        try await Fixture.with { f in
            let sheets = try await f.task("Change sheets", .everySoOften, .days(every: 7, start: Week.mon), slots: [f.anytime], seed: Week.mon)
            let plants = try await f.task("Water plants", .routineChore, .weeks(every: 1, on: [.monday, .thursday], start: Week.mon))

            // Sheets: done Mon and again Wed (today), then the Wed tick is undone.
            try await f.act(.complete, sheets, slot: f.anytime, on: Week.mon)
            let wedSheets = try await f.act(.complete, sheets, slot: f.anytime, on: Week.mon + 7, actedOn: Week.mon + 9)
            try await f.store.tasks.revoke(wedSheets, by: f.me)
            // Plants: the Thu tick cleared the backlog since Mon, and is undone.
            let thuPlants = try await f.act(.complete, plants, on: Week.thu)
            try await f.store.tasks.revoke(thuPlants, by: f.me)

            let items = try await f.items(Week.mon + 9)
            let sheetsItem = try #require(items.first { $0.task.id == sheets })
            #expect(sheetsItem.resolution == .open && sheetsItem.overdueSince == Week.mon + 7 && sheetsItem.daysOverdue == 2)
            let plantsItem = try #require(items.first { $0.task.id == plants })
            #expect(plantsItem.resolution == .open && plantsItem.overdueSince == Week.mon)
        }
    }
}
