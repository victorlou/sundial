import PowerSync

/// The PowerSync client schema (architecture §6). Column names are the Postgres contract P2's migrations follow.
///
/// - Changes are additive only (06 §5): a new column reads null on existing rows.
/// - `LogicalDate` values are TEXT `YYYY-MM-DD`; instants are ISO-8601 TEXT in UTC; booleans are INTEGER 0/1;
///   sets, lists, maps, and `pattern` are JSON TEXT (DM-14, DM-27). Enum values are snake_case strings.
/// - Every synced table has `deleted_at` and `deletion_id` (ADR-011). The client never issues a DELETE.
public enum SundialSchema {
    public static let profiles = Table(
        name: "profiles",
        columns: [
            .text("display_name"), .text("avatar_emoji"), .text("avatar_color"), .integer("day_start_minutes"),
            .text("created_at"), .text("deleted_at"), .text("deletion_id"),
        ]
    )

    public static let households = Table(
        name: "households",
        columns: [
            .text("name"), .text("created_by_profile_id"),
            .text("created_at"), .text("deleted_at"), .text("deletion_id"),
        ]
    )

    public static let memberships = Table(
        name: "memberships",
        columns: [
            .text("profile_id"), .text("household_id"), .text("capabilities"), .text("joined_at"), .text("left_at"),
            // The leaver snapshot (DM-22), set when the membership closes.
            .text("display_name"), .text("avatar_emoji"), .text("avatar_color"),
            .text("deleted_at"), .text("deletion_id"),
        ],
        indexes: [
            .ascending(name: "profile", column: "profile_id"),
            .ascending(name: "household", column: "household_id"),
        ]
    )

    public static let slots = Table(
        name: "slots",
        columns: [
            .text("household_id"), .text("name"), .integer("sort_order"), .integer("is_anytime"), .text("archived_at"),
            .text("created_at"), .text("deleted_at"), .text("deletion_id"),
        ],
        indexes: [.ascending(name: "household", columns: ["household_id", "sort_order"])]
    )

    public static let tasks = Table(
        name: "tasks",
        columns: [
            // Scope: exactly one of these is set (DM-15).
            .text("owner_profile_id"), .text("household_id"),
            .text("title"), .text("notes"), .text("icon"), .integer("points"),
            .text("created_by_profile_id"), .text("created_at"), .text("archived_at"),
            .text("deleted_at"), .text("deletion_id"),
        ],
        indexes: [
            .ascending(name: "owner", column: "owner_profile_id"),
            .ascending(name: "household", column: "household_id"),
        ]
    )

    public static let ruleVersions = Table(
        name: "rule_versions",
        columns: [
            .text("task_id"), .text("owner_profile_id"), .text("household_id"), .text("effective_from"),
            .text("anchor"), .text("pattern"), .text("slot_ids"), .text("slot_map"), .text("miss_policy"),
            .text("assignment_kind"), .text("profile_ids"), .text("floating_seed"),
            .text("created_at"), .text("deleted_at"), .text("deletion_id"),
        ],
        indexes: [.ascending(name: "task", columns: ["task_id", "effective_from"])]
    )

    public static let occurrenceActions = Table(
        name: "occurrence_actions",
        columns: [
            .text("task_id"), .text("owner_profile_id"), .text("household_id"), .text("kind"),
            .text("slot_id"), .text("assignee_profile_id"), .text("occurrence_date"), .text("acted_on"),
            .text("actor_profile_id"), .text("snooze_until"), .text("occurred_at"), .text("tz_id"),
            // Set by the server (§2.8). The client reads them and never writes them.
            .text("recorded_by_account_id"), .text("received_at"),
            .text("revoked_at"), .text("revoked_by_profile_id"),
            .text("deleted_at"), .text("deletion_id"),
        ],
        // The Today query seeks the latest actions of each lane and kind through these (architecture §4.1).
        indexes: [
            .ascending(name: "lane_acted_on", columns: ["task_id", "slot_id", "assignee_profile_id", "kind", "acted_on"]),
            .ascending(name: "lane_occurrence", columns: ["task_id", "slot_id", "assignee_profile_id", "kind", "occurrence_date"]),
        ]
    )

    /// Local-only: the latest logical date this device has used for each profile, keyed by profile ID (DM-20).
    /// Per device, so it never syncs.
    public static let deviceLogicalDates = Table(
        name: "device_logical_dates",
        columns: [.text("latest_date")],
        localOnly: true
    )

    public static let schema = Schema(tables: [
        profiles, households, memberships, slots, tasks, ruleVersions, occurrenceActions, deviceLogicalDates,
    ])
}
