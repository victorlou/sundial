// The protocols Data implements and screens depend on (architecture §3, ADR-008).
// Observations re-emit whenever the rows behind them change (architecture §4.1).
// Write methods take drafts: Data generates every ID (architecture §6).

/// The local profile, its household, and the household's slots.
public protocol HomeRepository: Sendable {
    /// Creates the household of one on first launch (domain model §3.1, *Create*): a profile, a household, a
    /// membership with every capability, and the default slots. Afterwards it returns what exists, so it's
    /// safe to call on every launch.
    func bootstrap() async throws -> Home
    /// Every slot of the household, archived ones included (Today needs them, DM-19), sorted by `sortOrder`.
    func observeSlots(household: HouseholdID) -> AsyncThrowingStream<[Slot], Error>
    /// Adds a slot after the others, before Anytime (FR-02).
    @discardableResult
    func addSlot(named name: String, household: HouseholdID) async throws -> SlotID
    func renameSlot(_ id: SlotID, to name: String) async throws
    /// `ids` are the household's active slots other than Anytime, in their new order. Anytime always sorts last.
    func reorderSlots(_ ids: [SlotID], household: HouseholdID) async throws
    /// Removes a slot (FR-02). Its lanes keep their history and show under Anytime (DM-19).
    /// Throws `RepositoryError.anytimeSlotIsPermanent` for Anytime.
    func archiveSlot(_ id: SlotID) async throws
}

public protocol ProfileRepository: Sendable {
    func observeProfile(_ id: ProfileID) -> AsyncThrowingStream<Profile?, Error>
    /// FR-19. `minutes` is after midnight, 0..<1440.
    func setDayStart(_ minutes: Int, for profile: ProfileID) async throws
}

/// What `TodayBuilder.build` needs besides the viewer and the date.
public struct TodayInputs: Hashable, Sendable {
    /// The viewer's visible tasks that aren't archived, with all their versions and only the actions
    /// Today needs (architecture §4.1), never the full history.
    public var tasks: [TaskRecord]
    /// The household's slots, archived ones included.
    public var slots: [Slot]
    /// Profiles with an open membership in the household.
    public var openMembers: Set<ProfileID>

    public init(tasks: [TaskRecord], slots: [Slot], openMembers: Set<ProfileID>) {
        self.tasks = tasks
        self.slots = slots
        self.openMembers = openMembers
    }
}

/// A new task, before Data gives it an ID.
public struct TaskDraft: Hashable, Sendable {
    public var scope: Scope
    public var title: String
    public var notes: String?
    public var icon: String?
    public var points: Int
    public var createdByProfileId: ProfileID

    public init(scope: Scope, title: String, notes: String? = nil, icon: String? = nil, points: Int = 0, createdByProfileId: ProfileID) {
        self.scope = scope
        self.title = title
        self.notes = notes
        self.icon = icon
        self.points = points
        self.createdByProfileId = createdByProfileId
    }
}

/// A rule version before Data gives it its deterministic ID, UUIDv5(taskId, effectiveFrom) (§2.7).
public struct RuleDraft: Hashable, Sendable {
    public var effectiveFrom: LogicalDate
    public var anchor: Anchor
    public var pattern: Pattern
    public var slotIds: [SlotID]
    public var slotMap: [SlotID: SlotID]?
    public var missPolicy: MissPolicy
    public var assignment: Assignment
    public var floatingSeed: LogicalDate?

    public init(
        effectiveFrom: LogicalDate, anchor: Anchor, pattern: Pattern, slotIds: [SlotID], slotMap: [SlotID: SlotID]? = nil,
        missPolicy: MissPolicy, assignment: Assignment, floatingSeed: LogicalDate? = nil
    ) {
        self.effectiveFrom = effectiveFrom
        self.anchor = anchor
        self.pattern = pattern
        self.slotIds = slotIds
        self.slotMap = slotMap
        self.missPolicy = missPolicy
        self.assignment = assignment
        self.floatingSeed = floatingSeed
    }
}

public protocol TaskRepository: Sendable {
    /// Today's inputs for `viewer` on `date` (architecture §4.1).
    func observeTodayInputs(viewer: ProfileID, household: HouseholdID, date: LogicalDate) -> AsyncThrowingStream<TodayInputs, Error>
    /// The tasks `viewer` can see, archived ones included, sorted by title.
    func observeTasks(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskDefinition], Error>
    /// The Tasks list (design §6): the tasks `viewer` can see, archived ones included, sorted by title, each with
    /// every version and the whole history of its unrevoked completions and skips, which the stats need (§5.9).
    func observeTaskRecords(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskRecord], Error>
    /// One task with every version and every action, revoked ones included, in the order they were made.
    func record(of id: TaskID) async throws -> TaskRecord?
    /// `record(of:)`, read again whenever the task, its versions, or its actions change. Nil once the task is gone.
    func observeRecord(of id: TaskID) -> AsyncThrowingStream<TaskRecord?, Error>
    /// Writes the task and its first rule version together. `today` is the writer's logical date.
    @discardableResult
    func createTask(_ task: TaskDraft, firstVersion: RuleDraft, today: LogicalDate) async throws -> TaskID
    /// Writes a version effective `rule.effectiveFrom`. A second save for the same date updates the same row (C5).
    @discardableResult
    func saveVersion(_ rule: RuleDraft, for task: TaskID, today: LogicalDate) async throws -> RuleVersionID
    /// Changes the title, notes, icon, and points. Scope changes are a lifecycle operation (§3.1).
    func updateTask(_ task: TaskDefinition) async throws
    /// Hides the task and keeps its history (§2.6).
    func archiveTask(_ id: TaskID) async throws
}

/// A new occurrence action, before Data gives it an ID.
public struct ActionDraft: Hashable, Sendable {
    public var taskId: TaskID
    public var kind: ActionKind
    public var slotId: SlotID
    public var assigneeProfileId: ProfileID?
    public var occurrenceDate: LogicalDate
    public var actedOn: LogicalDate
    public var actorProfileId: ProfileID
    public var snoozeUntil: LogicalDate?

    public init(
        taskId: TaskID, kind: ActionKind, slotId: SlotID, assigneeProfileId: ProfileID?, occurrenceDate: LogicalDate,
        actedOn: LogicalDate, actorProfileId: ProfileID, snoozeUntil: LogicalDate? = nil
    ) {
        self.taskId = taskId
        self.kind = kind
        self.slotId = slotId
        self.assigneeProfileId = assigneeProfileId
        self.occurrenceDate = occurrenceDate
        self.actedOn = actedOn
        self.actorProfileId = actorProfileId
        self.snoozeUntil = snoozeUntil
    }
}

public protocol ActionRepository: Sendable {
    /// Appends an action (FR-03, FR-04, FR-06), after checking it against `today` (DM-05, DM-07).
    @discardableResult
    func record(_ action: ActionDraft, today: LogicalDate) async throws -> ActionID
    /// Undo (E6). `revokedAt` is set only once: revoking again changes nothing (C4).
    func revoke(_ id: ActionID, by profile: ProfileID) async throws
}

/// Today's logical date for a profile (domain model §4). It never goes backwards on a device (DM-20).
public protocol LogicalDateProvider: Sendable {
    func logicalDate(for profile: Profile) async throws -> LogicalDate
    /// The date now, then each time it changes: at the profile's day start, when the time zone or the clock
    /// changes, or when the day start is edited (architecture §4.1).
    func observeLogicalDate(for profile: ProfileID) -> AsyncThrowingStream<LogicalDate, Error>
}

public enum RepositoryError: Error, Hashable, Sendable {
    case notFound
    case invalidRule([RuleValidationError])
    case invalidAction([ActionValidationError])
    /// Exactly one Anytime slot per household, and it can't be removed (§2.5).
    case anytimeSlotIsPermanent
    /// `reorderSlots` must list exactly the household's active slots other than Anytime.
    case slotOrderMismatch
    case invalidDayStart
    case emptyName
}
