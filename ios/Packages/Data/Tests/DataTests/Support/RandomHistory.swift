@testable import Data
import Domain
import Foundation

/// A small seeded generator (SplitMix64), so a failing case can be replayed from its seed.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
    mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
    mutating func pick<T>(_ values: [T]) -> T { values.randomElement(using: &self)! }
}

/// Random task histories over every pattern, policy, assignment, remap, snooze, revoke, and future-dated action
/// (E5), for checking the windowed Today query against the full history.
struct RandomHistory {
    let me: ProfileID
    let household: HouseholdID
    let slots: [SlotID]
    /// Not a member of the household, so `each` lanes for them drop out (§5.2).
    let stranger: ProfileID = "00000000-0000-4000-8000-000000000099"
    let start: LogicalDate

    func tasks(count: Int, actions: ClosedRange<Int>, span: Int, using rng: inout SeededRandom) throws -> [TaskRecord] {
        try (0..<count).map { _ in try task(actions: actions, span: span, using: &rng) }
    }

    func task(actions actionRange: ClosedRange<Int>, span: Int, using rng: inout SeededRandom) throws -> TaskRecord {
        let id = TaskID(rawValue: Stored.newID())
        let scope: Scope = rng.chance(0.7) ? .personal(me) : .household(household)
        let task = TaskDefinition(
            id: id, scope: scope, title: "Task \(rng.int(1...20))", createdByProfileId: me, isArchived: rng.chance(0.05)
        )

        var versions: [RuleVersion] = []
        var date = start + rng.int(0...(span / 4))
        for index in 0..<rng.int(1...4) {
            let floating = rng.chance(0.3)
            var slotIds = Array(slots.shuffled(using: &rng).prefix(floating ? 1 : rng.int(1...3)))
            var slotMap: [SlotID: SlotID]?
            if index > 0, rng.chance(0.25), let previous = versions.last {
                // A remap version moves the previous version's slots (§5.10).
                let map = Dictionary(uniqueKeysWithValues: previous.slotIds.map { ($0, rng.pick(slots)) })
                slotMap = map
                slotIds = Array(Set(map.values)).sorted()
                if floating { slotIds = Array(slotIds.prefix(1)) }
            }
            let assignment: Assignment = switch scope {
            case .personal: .personal
            case .household: rng.chance(0.5) ? .anyOf([me]) : .each(rng.chance(0.5) ? [me] : [me, stranger])
            }
            versions.append(RuleVersion(
                id: try UUIDv5.ruleVersionID(task: id, effectiveFrom: date), taskId: id, effectiveFrom: date,
                anchor: floating ? .floating : .fixed, pattern: pattern(floating: floating, near: date, using: &rng), slotIds: slotIds,
                slotMap: slotMap, missPolicy: floating ? .carryOver : rng.pick([.vanish, .markMissed, .carryOver]),
                assignment: assignment, floatingSeed: floating ? date + rng.int(-10...10) : nil
            ))
            date = date + rng.int(1...(span / 3))
        }

        let usedSlots = Array(Set(versions.flatMap(\.slotIds)))
        let actions = (0..<rng.int(actionRange)).map { _ -> OccurrenceAction in
            let kind = rng.pick([ActionKind.complete, .complete, .complete, .skip, .snooze])
            let occurrence = start + rng.int(-5...span)
            // Mostly on the day, sometimes much later: a carried or floating item can target an old occurrence (DM-07),
            // so the latest occurrence and the latest acted-on date often belong to different actions.
            let actedOn = occurrence + (rng.chance(0.6) ? rng.int(-1...2) : rng.int(3...60))
            let assignee: ProfileID? = switch versions.last!.assignment {
            case .anyOf: rng.chance(0.9) ? nil : me
            default: me
            }
            return OccurrenceAction(
                id: ActionID(rawValue: Stored.newID()), taskId: id, kind: kind, slotId: rng.pick(usedSlots), assigneeProfileId: assignee,
                occurrenceDate: occurrence, actedOn: actedOn, actorProfileId: me,
                snoozeUntil: kind == .snooze ? actedOn + rng.int(1...40) : nil, isRevoked: rng.chance(0.15)
            )
        }
        return TaskRecord(task: task, versions: versions, actions: actions)
    }

    func pattern(floating: Bool, near date: LogicalDate, using rng: inout SeededRandom) -> Pattern {
        let start = date - rng.int(0...20)
        if floating {
            return rng.pick([
                .days(every: rng.int(1...10), start: start),
                .weeks(every: rng.int(1...3), on: [], start: start),
                .months(every: rng.int(1...2), on: nil, start: start),
            ])
        }
        switch rng.int(0...4) {
        case 0: return .once(date: rng.chance(0.5) ? nil : date + rng.int(0...30))
        case 1: return .days(every: rng.int(1...5), start: start)
        case 2:
            let weekdays = Set(Weekday.allCases.shuffled(using: &rng).prefix(rng.int(1...4)))
            return .weeks(every: rng.int(1...2), on: weekdays, start: start)
        case 3: return .months(every: rng.int(1...2), on: .day(rng.int(1...31)), start: start)
        default:
            return .months(
                every: 1, on: .weekday(rng.pick([.first, .second, .third, .fourth, .last]), rng.pick(Weekday.allCases)), start: start
            )
        }
    }
}

extension TestStore {
    /// Writes records as they are, without the repositories' checks, so histories can hold anything a synced
    /// device might: past-dated versions, future-dated actions, and revoked ones.
    func insert(_ records: [TaskRecord]) async throws {
        let now = Stored.instant(clock.now())
        try await db.writeTransaction { tx in
            for record in records {
                let task = record.task
                let (owner, household) = LocalTaskRepository.scopeColumns(task.scope)
                try tx.execute(
                    sql: """
                        INSERT INTO tasks (id, owner_profile_id, household_id, title, points, created_by_profile_id, created_at, archived_at)
                        VALUES (?, ?, ?, ?, 0, ?, ?, ?)
                        """,
                    parameters: [task.id.rawValue, owner, household, task.title, task.createdByProfileId.rawValue, now, task.isArchived ? now : nil]
                )
                for version in record.versions {
                    try LocalTaskRepository.write(version, scope: task.scope, now: now, tx)
                }
                for action in record.actions {
                    try tx.execute(
                        sql: """
                            INSERT INTO occurrence_actions (id, task_id, owner_profile_id, household_id, kind, slot_id, assignee_profile_id,
                                occurrence_date, acted_on, actor_profile_id, snooze_until, revoked_at)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                            """,
                        parameters: [
                            action.id.rawValue, task.id.rawValue, owner, household, Stored.text(action.kind), action.slotId.rawValue,
                            action.assigneeProfileId?.rawValue, Stored.date(action.occurrenceDate), Stored.date(action.actedOn),
                            action.actorProfileId.rawValue, action.snoozeUntil.map(Stored.date), action.isRevoked ? now : nil,
                        ]
                    )
                }
            }
        }
    }
}
