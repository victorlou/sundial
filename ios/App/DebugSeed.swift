#if DEBUG
import Data
import Domain
import Foundation

/// Debug builds only (06 §3): the `-seedExampleTasks` launch argument adds example tasks, when the profile has no
/// tasks yet: one per preset, plus a habit in two slots. Each starts 16 weeks back with a made-up history, so Today
/// has late items and the history grid has something to show. The history is the same on every run.
enum DebugSeed {
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedExampleTasks")
    }

    static func run(_ store: LocalStore) async {
        do {
            let home = try await store.home.bootstrap()
            let me = home.profile.id
            guard try await first(store.tasks.observeTasks(viewer: me, household: home.household.id)).isEmpty else { return }
            let slots = try await first(store.home.observeSlots(household: home.household.id)).filter { !$0.isArchived }
            let today = try await store.dayBoundary.logicalDate(for: home.profile)
            try await Seeder(store: store, me: me, slots: slots, today: today).run()
        } catch {
            print("DebugSeed failed: \(error)")
        }
    }

    private static func first<Value>(_ stream: AsyncThrowingStream<Value, Error>) async throws -> Value {
        for try await value in stream { return value }
        throw CancellationError()
    }
}

/// Writes the examples through the repositories, each write checked against the day it pretends to be made on,
/// as if the app had been in use since `start`.
private struct Seeder {
    let store: LocalStore
    let me: ProfileID
    let slots: [Slot]
    let today: LogicalDate
    /// The first Sunday of the history grid's 16 weeks.
    var start: LogicalDate { today.startOfWeek - 7 * 15 }

    func run() async throws {
        var rng = SplitMix(seed: 2026)
        try await floss(&rng)
        try await brushTeeth(&rng)
        try await stretch(&rng)
        try await plants(&rng)
        try await sheets(&rng)
        try await create("Renew passport", nil, .toDo, .once(date: nil), ["Anytime"], from: today)
    }

    /// Habit: mostly done, some missed and skipped days, and a streak running up to yesterday.
    func floss(_ rng: inout SplitMix) async throws {
        let (task, evening) = try await create("Floss", "mouth", .habit, .days(every: 1, start: start), ["Evening"])
        for day in days(until: today) {
            let roll = rng.unit()
            if day >= today - 9 || roll < 0.8 {
                try await act(.complete, task, evening[0], day)
            } else if roll < 0.87 {
                try await act(.skip, task, evening[0], day)
            }
        }
    }

    /// A habit in two slots, so some days have only one slot done (DM-13).
    func brushTeeth(_ rng: inout SplitMix) async throws {
        let (task, slots) = try await create("Brush teeth", "mouth", .habit, .days(every: 1, start: start), ["Morning", "Evening"])
        for day in days(until: today) {
            let roll = rng.unit()
            let recent = day >= today - 3
            if recent || roll < 0.9 { try await act(.complete, task, slots[0], day) }
            if recent || (roll >= 0.08 && roll < 0.82) { try await act(.complete, task, slots[1], day) }
        }
        try await act(.complete, task, slots[0], today)
    }

    /// Nice to do: done about half the time; the other days are let go.
    func stretch(_ rng: inout SplitMix) async throws {
        let (task, morning) = try await create("Stretch", "figure.flexibility", .niceToDo, .days(every: 1, start: start), ["Morning"])
        for day in days(until: today) where rng.unit() < 0.55 {
            try await act(.complete, task, morning[0], day)
        }
    }

    /// Routine chore on Mon and Thu: mostly on the day, sometimes a day or two late, now and then skipped. The latest
    /// due date is left open, so Today carries it.
    func plants(_ rng: inout SplitMix) async throws {
        let weekdays: Set<Weekday> = [.monday, .thursday]
        let (task, anytime) = try await create("Water plants", "leaf", .routineChore, .weeks(every: 1, on: weekdays, start: start), ["Anytime"])
        let due = days(until: today).filter { weekdays.contains($0.weekday) }
        for (index, day) in due.enumerated() where index < due.count - 1 {
            let roll = rng.unit()
            if roll < 0.7 {
                try await act(.complete, task, anytime[0], day)
            } else if roll < 0.9 {
                // Late, but before the next due date, so the tick targets this one (§5.4).
                let late = min(day + rng.int(1...2), due[index + 1] - 1)
                try await act(.complete, task, anytime[0], day, actedOn: late)
            } else {
                try await act(.skip, task, anytime[0], day)
            }
        }
    }

    /// Every so often, every 7 days: done 6–10 days apart, a skip or two, one snooze, and late now.
    func sheets(_ rng: inout SplitMix) async throws {
        let (task, anytime) = try await create("Change sheets", "bed.double", .everySoOften, .days(every: 7, start: start), ["Anytime"],
                                               seed: start + 3)
        var next = start + 3
        var snoozed = false
        while true {
            var acted = next + rng.int(-1...3)
            guard acted <= today - 9 else { break }
            if !snoozed, acted > next, acted - start > 40 {
                // Snoozed on the day it was due, then done when it came back.
                try await act(.snooze, task, anytime[0], next, actedOn: next, snoozeUntil: next + 2)
                acted = next + 2
                snoozed = true
            }
            // Done a day early targets that day: an action never targets a day after it's made (DM-07).
            try await act(rng.unit() < 0.12 ? .skip : .complete, task, anytime[0], min(next, acted), actedOn: acted)
            next = acted + 7
        }
    }

    // MARK: Writing

    /// Creates a task whose first version starts at `from` (default: the grid's first Sunday). Returns its slot IDs.
    @discardableResult
    func create(
        _ title: String, _ icon: String?, _ preset: Preset, _ pattern: Pattern, _ slotNames: [String],
        from: LogicalDate? = nil, seed: LogicalDate? = nil
    ) async throws -> (TaskID, [SlotID]) {
        let from = from ?? start
        let ids = slotNames.map { name in (slots.first { $0.name == name } ?? slots.first(where: \.isAnytime) ?? slots[0]).id }
        let task = try await store.tasks.createTask(
            TaskDraft(scope: .personal(me), title: title, icon: icon, createdByProfileId: me),
            firstVersion: RuleDraft(
                effectiveFrom: from, anchor: preset.anchor, pattern: pattern, slotIds: ids, missPolicy: preset.missPolicy,
                assignment: .personal, floatingSeed: preset.anchor == .floating ? (seed ?? from) : nil
            ),
            today: from
        )
        return (task, ids)
    }

    func act(
        _ kind: ActionKind, _ task: TaskID, _ slot: SlotID, _ occurrence: LogicalDate, actedOn: LogicalDate? = nil,
        snoozeUntil: LogicalDate? = nil
    ) async throws {
        let acted = actedOn ?? occurrence
        try await store.tasks.record(
            ActionDraft(
                taskId: task, kind: kind, slotId: slot, assigneeProfileId: me, occurrenceDate: occurrence, actedOn: acted,
                actorProfileId: me, snoozeUntil: snoozeUntil
            ),
            today: acted
        )
    }

    /// Every day from `start` up to the day before `end`.
    func days(until end: LogicalDate) -> [LogicalDate] {
        (0..<(end - start)).map { start + $0 }
    }
}

/// A small seeded generator (SplitMix64), so the examples are the same on every run.
private struct SplitMix {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
}
#endif
