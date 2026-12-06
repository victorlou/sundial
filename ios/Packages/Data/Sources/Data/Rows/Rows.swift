import Domain
import OSLog
import PowerSync

let dataLog = Logger(subsystem: "io.github.victorlou.sundial", category: "Data")

/// A row mapped to a domain value, or why it couldn't be. Reads skip unreadable rows and log them, so a row
/// from a newer build can't take a whole screen down.
enum Mapped<Value: Sendable>: Sendable {
    case value(Value)
    case unreadable(table: String, id: String, reason: String)

    static func map(_ table: String, _ cursor: SqlCursor, _ body: () throws -> Value) -> Mapped {
        do {
            return .value(try body())
        } catch {
            let id = (try? cursor.getStringOptional(name: "id")) ?? nil
            return .unreadable(table: table, id: id ?? "?", reason: String(describing: error))
        }
    }
}

extension Array {
    /// The readable values. Each unreadable row is logged.
    func readable<Value>() -> [Value] where Element == Mapped<Value> {
        compactMap { mapped in
            switch mapped {
            case .value(let value):
                return value
            case .unreadable(let table, let id, let reason):
                dataLog.error("Skipped unreadable \(table, privacy: .public) row \(id, privacy: .public): \(reason, privacy: .public)")
                return nil
            }
        }
    }
}

/// Column lists and cursor mappers, one per table. Every SELECT reads these exact columns, by name.
enum Rows {
    static let profileColumns = "id, display_name, avatar_emoji, avatar_color, day_start_minutes"

    @Sendable static func profile(_ c: SqlCursor) -> Mapped<Profile> {
        .map("profiles", c) {
            Profile(
                id: ProfileID(rawValue: try c.getString(name: "id")),
                displayName: try c.getStringOptional(name: "display_name") ?? "",
                avatarEmoji: try c.getStringOptional(name: "avatar_emoji"),
                avatarColor: try c.getStringOptional(name: "avatar_color"),
                dayStartMinutes: try c.getIntOptional(name: "day_start_minutes") ?? Profile.defaultDayStartMinutes
            )
        }
    }

    static let householdColumns = "id, name"

    @Sendable static func household(_ c: SqlCursor) -> Mapped<Household> {
        .map("households", c) {
            Household(id: HouseholdID(rawValue: try c.getString(name: "id")), name: try c.getStringOptional(name: "name") ?? "")
        }
    }

    static let membershipColumns = "id, profile_id, household_id, capabilities, left_at"

    @Sendable static func membership(_ c: SqlCursor) -> Mapped<Membership> {
        .map("memberships", c) {
            Membership(
                id: MembershipID(rawValue: try c.getString(name: "id")),
                profileId: ProfileID(rawValue: try c.getString(name: "profile_id")),
                householdId: HouseholdID(rawValue: try c.getString(name: "household_id")),
                capabilities: try Stored.capabilities(try c.getStringOptional(name: "capabilities")),
                isOpen: try c.getStringOptional(name: "left_at") == nil
            )
        }
    }

    static let slotColumns = "id, household_id, name, sort_order, is_anytime, archived_at"

    @Sendable static func slot(_ c: SqlCursor) -> Mapped<Slot> {
        .map("slots", c) {
            Slot(
                id: SlotID(rawValue: try c.getString(name: "id")),
                householdId: HouseholdID(rawValue: try c.getString(name: "household_id")),
                name: try c.getStringOptional(name: "name") ?? "",
                sortOrder: try c.getIntOptional(name: "sort_order") ?? 0,
                isAnytime: (try c.getIntOptional(name: "is_anytime") ?? 0) != 0,
                isArchived: try c.getStringOptional(name: "archived_at") != nil
            )
        }
    }

    static let taskColumns = "id, owner_profile_id, household_id, title, notes, icon, points, created_by_profile_id, archived_at"

    @Sendable static func task(_ c: SqlCursor) -> Mapped<TaskDefinition> {
        .map("tasks", c) {
            let scope: Scope
            switch (try c.getStringOptional(name: "owner_profile_id"), try c.getStringOptional(name: "household_id")) {
            case (let owner?, nil): scope = .personal(ProfileID(rawValue: owner))
            case (nil, let household?): scope = .household(HouseholdID(rawValue: household))
            default: throw DecodingFailure("Exactly one of owner_profile_id and household_id must be set (DM-15)")
            }
            return TaskDefinition(
                id: TaskID(rawValue: try c.getString(name: "id")),
                scope: scope,
                title: try c.getStringOptional(name: "title") ?? "",
                notes: try c.getStringOptional(name: "notes"),
                icon: try c.getStringOptional(name: "icon"),
                points: try c.getIntOptional(name: "points") ?? 0,
                createdByProfileId: ProfileID(rawValue: try c.getStringOptional(name: "created_by_profile_id") ?? ""),
                isArchived: try c.getStringOptional(name: "archived_at") != nil
            )
        }
    }

    static let ruleVersionColumns = """
        id, task_id, effective_from, anchor, pattern, slot_ids, slot_map, miss_policy, assignment_kind, profile_ids, floating_seed
        """

    @Sendable static func ruleVersion(_ c: SqlCursor) -> Mapped<RuleVersion> {
        .map("rule_versions", c) {
            RuleVersion(
                id: RuleVersionID(rawValue: try c.getString(name: "id")),
                taskId: TaskID(rawValue: try c.getString(name: "task_id")),
                effectiveFrom: try Stored.requiredDate(try c.getStringOptional(name: "effective_from"), "effective_from"),
                anchor: try Stored.anchor(try c.getStringOptional(name: "anchor")),
                pattern: try Stored.json(PatternJSON.self, try c.getStringOptional(name: "pattern"), "pattern").pattern(),
                slotIds: try Stored.ids(try c.getStringOptional(name: "slot_ids"), "slot_ids"),
                slotMap: try SlotMapColumn.decode(try c.getStringOptional(name: "slot_map")),
                missPolicy: try Stored.missPolicy(try c.getStringOptional(name: "miss_policy")),
                assignment: try AssignmentColumns.decode(
                    kind: try c.getStringOptional(name: "assignment_kind"), profileIds: try c.getStringOptional(name: "profile_ids")
                ),
                floatingSeed: try Stored.date(try c.getStringOptional(name: "floating_seed"))
            )
        }
    }

    static let actionColumns = """
        id, task_id, kind, slot_id, assignee_profile_id, occurrence_date, acted_on, actor_profile_id, snooze_until, revoked_at
        """

    @Sendable static func action(_ c: SqlCursor) -> Mapped<OccurrenceAction> {
        .map("occurrence_actions", c) {
            OccurrenceAction(
                id: ActionID(rawValue: try c.getString(name: "id")),
                taskId: TaskID(rawValue: try c.getString(name: "task_id")),
                kind: try Stored.actionKind(try c.getStringOptional(name: "kind")),
                slotId: SlotID(rawValue: try c.getString(name: "slot_id")),
                assigneeProfileId: try c.getStringOptional(name: "assignee_profile_id").map(ProfileID.init(rawValue:)),
                occurrenceDate: try Stored.requiredDate(try c.getStringOptional(name: "occurrence_date"), "occurrence_date"),
                actedOn: try Stored.requiredDate(try c.getStringOptional(name: "acted_on"), "acted_on"),
                actorProfileId: ProfileID(rawValue: try c.getString(name: "actor_profile_id")),
                snoozeUntil: try Stored.date(try c.getStringOptional(name: "snooze_until")),
                isRevoked: try c.getStringOptional(name: "revoked_at") != nil
            )
        }
    }
}

/// A rule version row, with its task ID even when the rest is unreadable.
struct VersionRow: Sendable {
    var taskId: TaskID
    var version: Mapped<RuleVersion>
}

extension Rows {
    @Sendable static func versionRow(_ c: SqlCursor) -> VersionRow {
        VersionRow(taskId: TaskID(rawValue: ((try? c.getStringOptional(name: "task_id")) ?? nil) ?? ""), version: ruleVersion(c))
    }

    /// Builds task records. A task with an unreadable version is left out whole, because the engine would
    /// read the wrong rules without it; that's logged.
    static func records(tasks: [TaskDefinition], versions: [VersionRow], actions: [OccurrenceAction]) -> [TaskRecord] {
        var versionsByTask: [TaskID: [RuleVersion]] = [:]
        var brokenTasks: Set<TaskID> = []
        for row in versions {
            switch row.version {
            case .value(let version):
                versionsByTask[version.taskId, default: []].append(version)
            case .unreadable(let table, let id, let reason):
                dataLog.error("Left out task \(row.taskId.rawValue, privacy: .public): unreadable \(table, privacy: .public) row \(id, privacy: .public): \(reason, privacy: .public)")
                brokenTasks.insert(row.taskId)
            }
        }
        let actionsByTask = Dictionary(grouping: actions, by: \.taskId)
        return tasks.filter { !brokenTasks.contains($0.id) }.map {
            TaskRecord(task: $0, versions: versionsByTask[$0.id] ?? [], actions: actionsByTask[$0.id] ?? [])
        }
    }
}
