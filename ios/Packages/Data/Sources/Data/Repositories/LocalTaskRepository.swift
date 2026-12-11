import Domain
import PowerSync

/// `TaskRepository` and `ActionRepository` over the local database.
public struct LocalTaskRepository: TaskRepository, ActionRepository {
    let db: any PowerSyncDatabaseProtocol
    let clock: DeviceClock

    public init(db: any PowerSyncDatabaseProtocol, clock: DeviceClock = .system) {
        self.db = db
        self.clock = clock
    }

    // MARK: Reads

    public func observeTodayInputs(viewer: ProfileID, household: HouseholdID, date: LogicalDate) -> AsyncThrowingStream<TodayInputs, Error> {
        db.observe(tables: ["tasks", "rule_versions", "occurrence_actions", "slots", "memberships"]) { tx in
            try TodayQuery.read(tx, viewer: viewer, household: household, date: date)
        }
    }

    public func observeTasks(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskDefinition], Error> {
        db.observe(tables: ["tasks"]) { tx in
            try tx.getAll(
                sql: """
                    SELECT \(Rows.taskColumns) FROM tasks
                    WHERE deleted_at IS NULL AND (owner_profile_id = ? OR household_id = ?)
                    ORDER BY title, id
                    """,
                parameters: [viewer.rawValue, household.rawValue],
                mapper: Rows.task
            ).readable()
        }
    }

    public func observeTaskRecords(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskRecord], Error> {
        db.observe(tables: ["tasks", "rule_versions", "occurrence_actions"]) { tx in
            try TaskListQuery.read(tx, viewer: viewer, household: household)
        }
    }

    public func record(of id: TaskID) async throws -> TaskRecord? {
        try await db.readTransaction { tx in try Self.fullRecord(tx, id) }
    }

    public func observeRecord(of id: TaskID) -> AsyncThrowingStream<TaskRecord?, Error> {
        db.observe(tables: ["tasks", "rule_versions", "occurrence_actions"]) { tx in try Self.fullRecord(tx, id) }
    }

    /// Every version and every action of one task, revoked ones included, in the order they were made.
    static func fullRecord(_ tx: any ConnectionContext, _ id: TaskID) throws -> TaskRecord? {
        guard let task = try tx.getOptional(
            sql: "SELECT \(Rows.taskColumns) FROM tasks WHERE id = ? AND deleted_at IS NULL", parameters: [id.rawValue], mapper: Rows.task
        ).flatMap({ [$0].readable().first }) else { return nil }
        let versions = try tx.getAll(
            sql: "SELECT \(Rows.ruleVersionColumns) FROM rule_versions WHERE task_id = ? AND deleted_at IS NULL ORDER BY effective_from",
            parameters: [id.rawValue], mapper: Rows.versionRow
        )
        let actions = try tx.getAll(
            sql: "SELECT \(Rows.actionColumns) FROM occurrence_actions WHERE task_id = ? AND deleted_at IS NULL ORDER BY occurred_at, id",
            parameters: [id.rawValue], mapper: Rows.action
        ).readable()
        return Rows.records(tasks: [task], versions: versions, actions: actions).first
    }

    // MARK: Task writes

    @discardableResult
    public func createTask(_ draft: TaskDraft, firstVersion rule: RuleDraft, today: LogicalDate) async throws -> TaskID {
        let id = TaskID(rawValue: Stored.newID())
        let task = TaskDefinition(
            id: id, scope: draft.scope, title: try LocalHomeRepository.validName(draft.title), notes: draft.notes, icon: draft.icon, points: draft.points,
            createdByProfileId: draft.createdByProfileId
        )
        let version = try Self.version(rule, task: task, today: today)
        let now = Stored.instant(clock.now())
        try await db.writeTransaction { tx in
            let (owner, household) = Self.scopeColumns(task.scope)
            try tx.execute(
                sql: """
                    INSERT INTO tasks (id, owner_profile_id, household_id, title, notes, icon, points, created_by_profile_id, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                parameters: [id.rawValue, owner, household, task.title, task.notes, task.icon, task.points, task.createdByProfileId.rawValue, now]
            )
            try Self.write(version, scope: task.scope, now: now, tx)
        }
        return id
    }

    @discardableResult
    public func saveVersion(_ rule: RuleDraft, for taskId: TaskID, today: LogicalDate) async throws -> RuleVersionID {
        let now = Stored.instant(clock.now())
        return try await db.writeTransaction { tx in
            guard let task = try tx.getOptional(
                sql: "SELECT \(Rows.taskColumns) FROM tasks WHERE id = ? AND deleted_at IS NULL", parameters: [taskId.rawValue], mapper: Rows.task
            ).flatMap({ [$0].readable().first }) else { throw RepositoryError.notFound }
            let version = try Self.version(rule, task: task, today: today)
            try Self.write(version, scope: task.scope, now: now, tx)
            return version.id
        }
    }

    public func updateTask(_ task: TaskDefinition) async throws {
        let title = try LocalHomeRepository.validName(task.title)
        try await db.writeTransaction { tx in
            try tx.requireRow("tasks", task.id.rawValue)
            try tx.execute(
                sql: "UPDATE tasks SET title = ?, notes = ?, icon = ?, points = ? WHERE id = ?",
                parameters: [title, task.notes, task.icon, task.points, task.id.rawValue]
            )
        }
    }

    public func archiveTask(_ id: TaskID) async throws {
        let now = Stored.instant(clock.now())
        try await db.writeTransaction { tx in
            try tx.requireRow("tasks", id.rawValue)
            try tx.execute(sql: "UPDATE tasks SET archived_at = ? WHERE id = ? AND archived_at IS NULL", parameters: [now, id.rawValue])
        }
    }

    /// A draft as a validated version with its deterministic ID (§2.7).
    static func version(_ rule: RuleDraft, task: TaskDefinition, today: LogicalDate) throws -> RuleVersion {
        let version = RuleVersion(
            id: try UUIDv5.ruleVersionID(task: task.id, effectiveFrom: rule.effectiveFrom), taskId: task.id,
            effectiveFrom: rule.effectiveFrom, anchor: rule.anchor, pattern: rule.pattern, slotIds: rule.slotIds, slotMap: rule.slotMap,
            missPolicy: rule.missPolicy, assignment: rule.assignment, floatingSeed: rule.floatingSeed
        )
        let errors = version.validate(scope: task.scope, today: today)
        guard errors.isEmpty else { throw RepositoryError.invalidRule(errors) }
        return version
    }

    /// Inserts the version, or updates the row a save on the same day already wrote (C5). An update queues a
    /// PATCH with only the changed columns, so two devices' edits merge column by column (architecture §4.2).
    static func write(_ version: RuleVersion, scope: Scope, now: String, _ tx: any ConnectionContext) throws {
        let (owner, household) = scopeColumns(scope)
        let assignment = AssignmentColumns.encode(version.assignment)
        let values: [Sendable?] = [
            version.taskId.rawValue, owner, household, Stored.date(version.effectiveFrom), Stored.text(version.anchor),
            Stored.json(PatternJSON(version.pattern)), Stored.ids(version.slotIds), SlotMapColumn.encode(version.slotMap),
            Stored.text(version.missPolicy), assignment.kind, assignment.profileIds, version.floatingSeed.map(Stored.date),
        ]
        let exists = try tx.getOptional(
            sql: "SELECT 1 FROM rule_versions WHERE id = ?", parameters: [version.id.rawValue]
        ) { _ in true } != nil
        if exists {
            try tx.execute(
                sql: """
                    UPDATE rule_versions SET task_id = ?, owner_profile_id = ?, household_id = ?, effective_from = ?, anchor = ?,
                        pattern = ?, slot_ids = ?, slot_map = ?, miss_policy = ?, assignment_kind = ?, profile_ids = ?, floating_seed = ?,
                        deleted_at = NULL, deletion_id = NULL
                    WHERE id = ?
                    """,
                parameters: values + [version.id.rawValue]
            )
        } else {
            try tx.execute(
                sql: """
                    INSERT INTO rule_versions (task_id, owner_profile_id, household_id, effective_from, anchor, pattern, slot_ids,
                        slot_map, miss_policy, assignment_kind, profile_ids, floating_seed, id, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                parameters: values + [version.id.rawValue, now]
            )
        }
    }

    /// DM-15: exactly one of `owner_profile_id` and `household_id` is set.
    static func scopeColumns(_ scope: Scope) -> (owner: String?, household: String?) {
        switch scope {
        case .personal(let owner): (owner.rawValue, nil)
        case .household(let household): (nil, household.rawValue)
        }
    }

    // MARK: ActionRepository

    @discardableResult
    public func record(_ draft: ActionDraft, today: LogicalDate) async throws -> ActionID {
        let id = ActionID(rawValue: Stored.newID())
        let action = OccurrenceAction(
            id: id, taskId: draft.taskId, kind: draft.kind, slotId: draft.slotId, assigneeProfileId: draft.assigneeProfileId,
            occurrenceDate: draft.occurrenceDate, actedOn: draft.actedOn, actorProfileId: draft.actorProfileId, snoozeUntil: draft.snoozeUntil
        )
        let occurredAt = Stored.instant(clock.now())
        let timeZone = clock.timeZone().identifier
        try await db.writeTransaction { tx in
            // The checks only need the task's versions (DM-05, DM-07), not its history.
            guard let task = try tx.getOptional(
                sql: "SELECT \(Rows.taskColumns) FROM tasks WHERE id = ? AND deleted_at IS NULL", parameters: [draft.taskId.rawValue],
                mapper: Rows.task
            ).flatMap({ [$0].readable().first }) else { throw RepositoryError.notFound }
            let versions = try tx.getAll(
                sql: "SELECT \(Rows.ruleVersionColumns) FROM rule_versions WHERE task_id = ? AND deleted_at IS NULL",
                parameters: [draft.taskId.rawValue], mapper: Rows.versionRow
            )
            guard let record = Rows.records(tasks: [task], versions: versions, actions: []).first else {
                throw DecodingFailure("The task's rules are unreadable")
            }
            let errors = RecurrenceEngine(record: record, today: today).validate(action)
            guard errors.isEmpty else { throw RepositoryError.invalidAction(errors) }

            // The scope is copied from the task (§2.8). From P2 the server copies it again (architecture §5.2).
            let (owner, household) = Self.scopeColumns(task.scope)
            try tx.execute(
                sql: """
                    INSERT INTO occurrence_actions (id, task_id, owner_profile_id, household_id, kind, slot_id, assignee_profile_id,
                        occurrence_date, acted_on, actor_profile_id, snooze_until, occurred_at, tz_id)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                parameters: [
                    id.rawValue, action.taskId.rawValue, owner, household, Stored.text(action.kind), action.slotId.rawValue,
                    action.assigneeProfileId?.rawValue, Stored.date(action.occurrenceDate), Stored.date(action.actedOn),
                    action.actorProfileId.rawValue, action.snoozeUntil.map(Stored.date), occurredAt, timeZone,
                ]
            )
        }
        return id
    }

    public func revoke(_ id: ActionID, by profile: ProfileID) async throws {
        let now = Stored.instant(clock.now())
        try await db.writeTransaction { tx in
            try tx.requireRow("occurrence_actions", id.rawValue)
            // `revokedAt` is set only once (C4).
            try tx.execute(
                sql: "UPDATE occurrence_actions SET revoked_at = ?, revoked_by_profile_id = ? WHERE id = ? AND revoked_at IS NULL",
                parameters: [now, profile.rawValue, id.rawValue]
            )
        }
    }
}

/// The Tasks list query (architecture §4.1): every task the viewer can see, archived ones included, sorted by
/// title, with all their versions and **the whole history** of their unrevoked completions and skips. A streak
/// can reach back to the task's first day (§5.9), so unlike Today it can't be windowed. Snoozes and undone actions
/// are left out, because no stat reads them. The list only reads while it's on screen.
enum TaskListQuery {
    static func read(_ tx: any ConnectionContext, viewer: ProfileID, household: HouseholdID) throws -> [TaskRecord] {
        let visible = "SELECT id FROM tasks WHERE deleted_at IS NULL AND (owner_profile_id = ?1 OR household_id = ?2)"
        let ids = [viewer.rawValue, household.rawValue]
        let tasks = try tx.getAll(
            sql: "SELECT \(Rows.taskColumns) FROM tasks WHERE id IN (\(visible)) ORDER BY title, id", parameters: ids, mapper: Rows.task
        ).readable()
        let versions = try tx.getAll(
            sql: "SELECT \(Rows.ruleVersionColumns) FROM rule_versions WHERE deleted_at IS NULL AND task_id IN (\(visible))",
            parameters: ids, mapper: Rows.versionRow
        )
        let actions = try tx.getAll(
            sql: """
                SELECT \(Rows.actionColumns) FROM occurrence_actions
                WHERE task_id IN (\(visible)) AND kind IN ('complete', 'skip') AND revoked_at IS NULL AND deleted_at IS NULL
                """,
            parameters: ids, mapper: Rows.action
        ).readable()
        return Rows.records(tasks: tasks, versions: versions, actions: actions)
    }
}

/// The Today query (architecture §4.1). It never loads the full history: for each task the viewer can see,
/// all its rule versions, and of its unrevoked actions only
///
/// - (a) those in the backfill window, by `acted_on` or `occurrence_date` (DM-07);
/// - (b) for each raw lane key (task, slot, assignee), the resolving action with the latest `occurrence_date`
///   (carryOver backlogs, §5.4) and the one with the latest `acted_on` (floating clocks, §5.5);
/// - (c) for each key, the snoozes of the latest day with one (§5.8).
///
/// Keys use the stored slot, before remaps. The engine carries old slots into their lane (§5.10), and the
/// latest of a lane is the latest of the latest per stored slot, so this is a superset of what it needs.
///
/// Every part is an index seek on the lane indexes (`SundialSchema.occurrenceActions`), never a scan of the
/// history: a PowerSync table is a view that extracts each column from JSON, so one pass over five years of
/// actions alone takes longer than a frame.
enum TodayQuery {
    static func read(_ tx: any ConnectionContext, viewer: ProfileID, household: HouseholdID, date: LogicalDate) throws -> TodayInputs {
        let visible = """
            SELECT id FROM tasks
            WHERE deleted_at IS NULL AND archived_at IS NULL AND (owner_profile_id = ?1 OR household_id = ?2)
            """
        let ids = [viewer.rawValue, household.rawValue]

        let tasks = try tx.getAll(
            sql: "SELECT \(Rows.taskColumns) FROM tasks WHERE id IN (\(visible))", parameters: ids, mapper: Rows.task
        ).readable()
        let versions = try tx.getAll(
            sql: "SELECT \(Rows.ruleVersionColumns) FROM rule_versions WHERE deleted_at IS NULL AND task_id IN (\(visible))",
            parameters: ids, mapper: Rows.versionRow
        )
        let actions = try tx.getAll(sql: actionsSQL(visible: visible), parameters: ids + [Stored.date(date - BackfillWindow.days)], mapper: Rows.action)
            .readable()

        let slots = try LocalHomeRepository.slots(tx, household: household)
        let members = try tx.getAll(
            sql: "SELECT profile_id FROM memberships WHERE household_id = ? AND left_at IS NULL AND deleted_at IS NULL",
            parameters: [household.rawValue]
        ) { c in ProfileID(rawValue: try c.getString(index: 0)) }

        return TodayInputs(
            tasks: Rows.records(tasks: tasks, versions: versions, actions: actions),
            slots: slots,
            openMembers: Set(members)
        )
    }

    /// `?1` viewer, `?2` household, `?3` the first day of the backfill window.
    static func actionsSQL(visible: String) -> String {
        let lane = "a.task_id = k.task_id AND a.slot_id = k.slot_id AND a.assignee_profile_id IS k.assignee"
        let live = "a.revoked_at IS NULL AND a.deleted_at IS NULL"
        func latest(_ kind: String, by order: String) -> String {
            "(SELECT a.id FROM occurrence_actions a WHERE \(lane) AND a.kind = '\(kind)' AND \(live) ORDER BY \(order) LIMIT 1)"
        }
        return """
            WITH keys AS MATERIALIZED (
                SELECT DISTINCT task_id, slot_id, assignee_profile_id AS assignee
                FROM occurrence_actions WHERE task_id IN (\(visible))
            ),
            latest AS MATERIALIZED (
                SELECT
                    \(latest("complete", by: "a.occurrence_date DESC")) AS complete_by_occurrence,
                    \(latest("skip", by: "a.occurrence_date DESC")) AS skip_by_occurrence,
                    \(latest("complete", by: "a.acted_on DESC")) AS complete_by_acted_on,
                    \(latest("skip", by: "a.acted_on DESC")) AS skip_by_acted_on,
                    -- The latest snooze's date. Every snooze of that day is kept, because a later snooze_until
                    -- breaks a same-day tie (§5.8), and the index orders by acted_on only.
                    (SELECT a.acted_on FROM occurrence_actions a
                     WHERE \(lane) AND a.kind = 'snooze' AND a.snooze_until IS NOT NULL AND \(live)
                     ORDER BY a.acted_on DESC LIMIT 1) AS snooze_acted_on,
                    k.task_id, k.slot_id, k.assignee
                FROM keys k
            ),
            -- CROSS JOIN keeps the keys as the outer loop (SQLite doesn't reorder it), so each key seeks its window.
            kept(id) AS (
                SELECT a.id FROM keys k CROSS JOIN occurrence_actions a
                    ON \(lane) AND a.kind IN ('complete', 'skip', 'snooze') AND a.acted_on >= ?3
                UNION
                SELECT a.id FROM keys k CROSS JOIN occurrence_actions a
                    ON \(lane) AND a.kind IN ('complete', 'skip', 'snooze') AND a.occurrence_date >= ?3
                UNION SELECT complete_by_occurrence FROM latest
                UNION SELECT skip_by_occurrence FROM latest
                UNION SELECT complete_by_acted_on FROM latest
                UNION SELECT skip_by_acted_on FROM latest
                UNION
                SELECT a.id FROM latest k CROSS JOIN occurrence_actions a
                    ON \(lane) AND a.kind = 'snooze' AND a.acted_on = k.snooze_acted_on
            )
            SELECT \(Rows.actionColumns) FROM occurrence_actions
            WHERE id IN (SELECT id FROM kept) AND revoked_at IS NULL AND deleted_at IS NULL
            """
    }
}
