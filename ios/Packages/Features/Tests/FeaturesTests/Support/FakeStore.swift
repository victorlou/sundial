import Domain
import Foundation
import Testing

/// In-memory stand-ins for the repositories and the date provider, so TodayModel runs without a database.
/// Every change re-emits Today's inputs, as the PowerSync watch does.
final class FakeStore: HomeRepository, ProfileRepository, TaskRepository, ActionRepository, LogicalDateProvider, @unchecked Sendable {
    static let me: ProfileID = "bob"
    static let home: HouseholdID = "home"
    static let morning: SlotID = "morning"
    static let evening: SlotID = "evening"
    static let anytime: SlotID = "anytime"
    static let slots = [
        Slot(id: morning, householdId: home, name: "Morning", sortOrder: 0),
        Slot(id: evening, householdId: home, name: "Evening", sortOrder: 2),
        Slot(id: anytime, householdId: home, name: "Anytime", sortOrder: 3, isAnytime: true),
    ]

    private let lock = NSLock()
    private var records: [TaskRecord]
    private var date: LogicalDate
    private var inputWatchers: [UUID: AsyncThrowingStream<TodayInputs, Error>.Continuation] = [:]
    private var dateWatchers: [UUID: AsyncThrowingStream<LogicalDate, Error>.Continuation] = [:]
    private var listWatchers: [UUID: AsyncThrowingStream<[TaskRecord], Error>.Continuation] = [:]
    private var recordWatchers: [UUID: (TaskID, AsyncThrowingStream<TaskRecord?, Error>.Continuation)] = [:]
    private var slotList = FakeStore.slots
    private var dayStart = Profile.defaultDayStartMinutes
    private var slotWatchers: [UUID: AsyncThrowingStream<[Slot], Error>.Continuation] = [:]
    private var profileWatchers: [UUID: AsyncThrowingStream<Profile?, Error>.Continuation] = [:]
    private var slotWrites: [String] = []
    private var recorded: [ActionDraft] = []
    private var revokedIDs: [ActionID] = []
    private var nextID = 0
    var failsWrites = false

    struct WriteFailed: Error {}

    init(_ records: [TaskRecord], today: LogicalDate) {
        self.records = records
        date = today
    }

    var drafts: [ActionDraft] { lock.withLock { recorded } }
    /// The slot writes, in order: "add Name", "rename id Name", "reorder id,id", "archive id".
    var slotLog: [String] { lock.withLock { slotWrites } }
    var currentSlots: [Slot] { lock.withLock { slotList } }
    var dayStartMinutes: Int { lock.withLock { dayStart } }
    var revoked: [ActionID] { lock.withLock { revokedIDs } }

    /// Moves the logical date on, as the day start passing does.
    func setDate(_ new: LogicalDate) {
        let watchers = lock.withLock {
            date = new
            return Array(dateWatchers.values)
        }
        watchers.forEach { $0.yield(new) }
    }

    private func changed() {
        let (watchers, inputs, lists, list, records) = lock.withLock {
            (Array(inputWatchers.values), currentInputs(), Array(listWatchers.values), currentList(),
             recordWatchers.values.map { id, continuation in (continuation, self.records.first { $0.task.id == id }) })
        }
        watchers.forEach { $0.yield(inputs) }
        lists.forEach { $0.yield(list) }
        records.forEach { continuation, record in continuation.yield(record) }
    }

    /// Sorted by title, with only unrevoked completions and skips, as the list query has them.
    private func currentList() -> [TaskRecord] {
        records.sorted { $0.task.title < $1.task.title }.map { record in
            TaskRecord(task: record.task, versions: record.versions, actions: record.actions.filter { !$0.isRevoked && $0.kind.isResolving })
        }
    }

    private func currentInputs() -> TodayInputs {
        TodayInputs(tasks: records, slots: slotList, openMembers: [Self.me])
    }

    // MARK: HomeRepository

    func bootstrap() async throws -> Home {
        Home(profile: currentProfile(), household: Household(id: Self.home, name: "Home"))
    }

    private func currentProfile() -> Profile {
        Profile(id: Self.me, displayName: "Bob", dayStartMinutes: lock.withLock { dayStart })
    }

    func observeSlots(household: HouseholdID) -> AsyncThrowingStream<[Slot], Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            let slots = lock.withLock {
                slotWatchers[id] = continuation
                return slotList
            }
            continuation.yield(slots)
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.slotWatchers.removeValue(forKey: id) } }
        }
    }

    /// Applies a slot write, logs it, and re-emits the slots and Today's inputs.
    private func changeSlots(_ entry: String, _ change: (inout [Slot]) throws -> Void) throws {
        let (watchers, slots) = try lock.withLock {
            if failsWrites { throw WriteFailed() }
            try change(&slotList)
            slotList.sort { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
            slotWrites.append(entry)
            return (Array(slotWatchers.values), slotList)
        }
        watchers.forEach { $0.yield(slots) }
        changed()
    }

    func addSlot(named name: String, household: HouseholdID) async throws -> SlotID {
        let id = SlotID(rawValue: "slot-\(UUID().uuidString.prefix(4))")
        try changeSlots("add \(name)") { slots in
            let active = slots.filter { !$0.isArchived && !$0.isAnytime }
            slots.append(Slot(id: id, householdId: Self.home, name: name, sortOrder: active.count))
            for index in slots.indices where slots[index].isAnytime { slots[index].sortOrder = active.count + 1 }
        }
        return id
    }

    func renameSlot(_ id: SlotID, to name: String) async throws {
        try changeSlots("rename \(id) \(name)") { slots in
            for index in slots.indices where slots[index].id == id { slots[index].name = name }
        }
    }

    func reorderSlots(_ ids: [SlotID], household: HouseholdID) async throws {
        try changeSlots("reorder \(ids.map(\.rawValue).joined(separator: ","))") { slots in
            for index in slots.indices {
                if let order = ids.firstIndex(of: slots[index].id) { slots[index].sortOrder = order }
                if slots[index].isAnytime { slots[index].sortOrder = ids.count }
            }
        }
    }

    func archiveSlot(_ id: SlotID) async throws {
        try changeSlots("archive \(id)") { slots in
            for index in slots.indices where slots[index].id == id {
                if slots[index].isAnytime { throw RepositoryError.anytimeSlotIsPermanent }
                slots[index].isArchived = true
            }
        }
    }

    // MARK: ProfileRepository

    func observeProfile(_ id: ProfileID) -> AsyncThrowingStream<Profile?, Error> {
        AsyncThrowingStream { continuation in
            let watcher = UUID()
            lock.withLock { profileWatchers[watcher] = continuation }
            continuation.yield(currentProfile())
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.profileWatchers.removeValue(forKey: watcher) } }
        }
    }

    func setDayStart(_ minutes: Int, for profile: ProfileID) async throws {
        let watchers = try lock.withLock {
            if failsWrites { throw WriteFailed() }
            guard (0..<1440).contains(minutes) else { throw RepositoryError.invalidDayStart }
            dayStart = minutes
            return Array(profileWatchers.values)
        }
        let profile = currentProfile()
        watchers.forEach { $0.yield(profile) }
    }

    // MARK: TaskRepository

    func observeTodayInputs(viewer: ProfileID, household: HouseholdID, date: LogicalDate) -> AsyncThrowingStream<TodayInputs, Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            let inputs = lock.withLock {
                inputWatchers[id] = continuation
                return currentInputs()
            }
            continuation.yield(inputs)
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.inputWatchers.removeValue(forKey: id) } }
        }
    }

    func observeTasks(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskDefinition], Error> {
        AsyncThrowingStream { $0.yield(lock.withLock { records.map(\.task) }) }
    }

    func record(of id: TaskID) async throws -> TaskRecord? {
        lock.withLock { records.first { $0.task.id == id } }
    }

    func observeTaskRecords(viewer: ProfileID, household: HouseholdID) -> AsyncThrowingStream<[TaskRecord], Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            let list = lock.withLock {
                listWatchers[id] = continuation
                return currentList()
            }
            continuation.yield(list)
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.listWatchers.removeValue(forKey: id) } }
        }
    }

    func observeRecord(of task: TaskID) -> AsyncThrowingStream<TaskRecord?, Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            let record = lock.withLock {
                recordWatchers[id] = (task, continuation)
                return records.first { $0.task.id == task }
            }
            continuation.yield(record)
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.recordWatchers.removeValue(forKey: id) } }
        }
    }

    private var createdTasks: [(TaskDraft, RuleDraft)] = []
    private var savedVersions: [(TaskID, RuleDraft)] = []
    private var updatedTasks: [TaskDefinition] = []
    private var archivedIDs: [TaskID] = []

    var created: [(task: TaskDraft, rule: RuleDraft)] { lock.withLock { createdTasks.map { ($0.0, $0.1) } } }
    var saved: [(task: TaskID, rule: RuleDraft)] { lock.withLock { savedVersions.map { ($0.0, $0.1) } } }
    var updated: [TaskDefinition] { lock.withLock { updatedTasks } }
    var archived: [TaskID] { lock.withLock { archivedIDs } }

    static func version(_ rule: RuleDraft, task: TaskID) -> RuleVersion {
        RuleVersion(
            id: RuleVersionID(rawValue: "\(task.rawValue)@\(rule.effectiveFrom)"), taskId: task, effectiveFrom: rule.effectiveFrom,
            anchor: rule.anchor, pattern: rule.pattern, slotIds: rule.slotIds, slotMap: rule.slotMap, missPolicy: rule.missPolicy,
            assignment: rule.assignment, floatingSeed: rule.floatingSeed
        )
    }

    func createTask(_ task: TaskDraft, firstVersion: RuleDraft, today: LogicalDate) async throws -> TaskID {
        let id: TaskID = try lock.withLock {
            if failsWrites { throw WriteFailed() }
            nextID += 1
            let id = TaskID(rawValue: "task-\(nextID)")
            createdTasks.append((task, firstVersion))
            let definition = TaskDefinition(id: id, scope: task.scope, title: task.title, notes: task.notes, icon: task.icon,
                                            createdByProfileId: task.createdByProfileId)
            records.append(TaskRecord(task: definition, versions: [Self.version(firstVersion, task: id)], actions: []))
            return id
        }
        changed()
        return id
    }

    func saveVersion(_ rule: RuleDraft, for task: TaskID, today: LogicalDate) async throws -> RuleVersionID {
        let version = Self.version(rule, task: task)
        try lock.withLock {
            if failsWrites { throw WriteFailed() }
            savedVersions.append((task, rule))
            records = records.map { record in
                record.task.id == task
                    ? TaskRecord(task: record.task, versions: record.versions.filter { $0.effectiveFrom != rule.effectiveFrom } + [version],
                                 actions: record.actions)
                    : record
            }
        }
        changed()
        return version.id
    }

    func updateTask(_ task: TaskDefinition) async throws {
        try lock.withLock {
            if failsWrites { throw WriteFailed() }
            updatedTasks.append(task)
            records = records.map { $0.task.id == task.id ? TaskRecord(task: task, versions: $0.versions, actions: $0.actions) : $0 }
        }
        changed()
    }

    func archiveTask(_ id: TaskID) async throws {
        try lock.withLock {
            if failsWrites { throw WriteFailed() }
            archivedIDs.append(id)
            records = records.map { record in
                var task = record.task
                if task.id == id { task.isArchived = true }
                return TaskRecord(task: task, versions: record.versions, actions: record.actions)
            }
        }
        changed()
    }

    // MARK: ActionRepository

    func record(_ action: ActionDraft, today: LogicalDate) async throws -> ActionID {
        let id: ActionID = try lock.withLock {
            if failsWrites { throw WriteFailed() }
            nextID += 1
            let id = ActionID(rawValue: "action-\(nextID)")
            recorded.append(action)
            let stored = OccurrenceAction(
                id: id, taskId: action.taskId, kind: action.kind, slotId: action.slotId, assigneeProfileId: action.assigneeProfileId,
                occurrenceDate: action.occurrenceDate, actedOn: action.actedOn, actorProfileId: action.actorProfileId,
                snoozeUntil: action.snoozeUntil
            )
            records = records.map { record in
                record.task.id == action.taskId
                    ? TaskRecord(task: record.task, versions: record.versions, actions: record.actions + [stored])
                    : record
            }
            return id
        }
        changed()
        return id
    }

    func revoke(_ id: ActionID, by profile: ProfileID) async throws {
        try lock.withLock {
            if failsWrites { throw WriteFailed() }
            revokedIDs.append(id)
            records = records.map { record in
                TaskRecord(task: record.task, versions: record.versions, actions: record.actions.map { action in
                    var action = action
                    if action.id == id { action.isRevoked = true }
                    return action
                })
            }
        }
        changed()
    }

    /// Adds an action without going through the model, as another device's tick would arrive.
    func insert(_ action: OccurrenceAction) {
        lock.withLock {
            records = records.map { record in
                record.task.id == action.taskId
                    ? TaskRecord(task: record.task, versions: record.versions, actions: record.actions + [action])
                    : record
            }
        }
        changed()
    }

    // MARK: LogicalDateProvider

    func logicalDate(for profile: Profile) async throws -> LogicalDate {
        lock.withLock { date }
    }

    func observeLogicalDate(for profile: ProfileID) -> AsyncThrowingStream<LogicalDate, Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            let current = lock.withLock {
                dateWatchers[id] = continuation
                return date
            }
            continuation.yield(current)
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.dateWatchers.removeValue(forKey: id) } }
        }
    }
}

// MARK: Test data

/// The domain model's worked week: Mon 2026-09-28 to Sun 2026-10-04.
enum Day {
    static let mon = LogicalDate(year: 2026, month: 9, day: 28)
    static let tue = mon + 1
    static let wed = mon + 2
    static let thu = mon + 3
    static let fri = mon + 4
    static let sat = mon + 5
}

enum Tasks {
    static func record(
        _ id: TaskID, _ title: String, _ pattern: Pattern, slot: SlotID, policy: MissPolicy,
        anchor: Anchor = .fixed, from: LogicalDate = Day.mon, seed: LogicalDate? = nil, actions: [OccurrenceAction] = []
    ) -> TaskRecord {
        TaskRecord(
            task: TaskDefinition(id: id, scope: .personal(FakeStore.me), title: title, createdByProfileId: FakeStore.me),
            versions: [RuleVersion(
                id: RuleVersionID(rawValue: "\(id.rawValue)@\(from)"), taskId: id, effectiveFrom: from, anchor: anchor, pattern: pattern,
                slotIds: [slot], missPolicy: policy, assignment: .personal, floatingSeed: seed
            )],
            actions: actions
        )
    }

    /// Habit: daily in the Evening, counted as missed.
    static let floss = record("floss", "Floss", .days(every: 1, start: Day.mon), slot: FakeStore.evening, policy: .markMissed)
    /// Nice to do: daily in the Morning, lets it go.
    static let stretch = record("stretch", "Stretch", .days(every: 1, start: Day.mon), slot: FakeStore.morning, policy: .vanish)
    /// Routine chore: Mon and Thu, carried over.
    static let plants = record("plants", "Water plants", .weeks(every: 1, on: [.monday, .thursday], start: Day.mon),
                               slot: FakeStore.anytime, policy: .carryOver)
    /// Every so often: floating, every 7 days.
    static let sheets = record("sheets", "Change sheets", .days(every: 7, start: Day.mon - 7), slot: FakeStore.anytime,
                               policy: .carryOver, anchor: .floating, from: Day.mon - 7, seed: Day.mon - 7)
}

func snoozeAction(_ task: TaskID, slot: SlotID, occurrence: LogicalDate, on day: LogicalDate, until: LogicalDate, id: String) -> OccurrenceAction {
    OccurrenceAction(
        id: ActionID(rawValue: id), taskId: task, kind: .snooze, slotId: slot, assigneeProfileId: FakeStore.me,
        occurrenceDate: occurrence, actedOn: day, actorProfileId: FakeStore.me, snoozeUntil: until
    )
}

/// Waits until `condition` holds, checking between turns of the main actor.
@MainActor
func eventually(_ what: String = "condition", _ condition: () -> Bool) async {
    for _ in 0..<400 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Timed out waiting for \(what)")
}
