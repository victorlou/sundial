import Domain
import Foundation
import Observation

/// The task editor (design §5): a new personal task, or an edit that applies from today (FR-18).
/// It knows the Domain protocols only (architecture §3).
@MainActor @Observable
public final class TaskEditorModel: Identifiable {
    public enum Mode: Equatable, Sendable {
        case new
        case edit(TaskID)
    }

    public nonisolated let id = UUID()
    public let mode: Mode
    var form: TaskForm?
    /// The form as it opened, so the sheet knows whether there's anything to lose.
    private(set) var original: TaskForm?
    /// The household's slots in order, Anytime last, archived ones left out.
    private(set) var slots: [Slot] = []
    private(set) var today: LogicalDate?
    /// One plain line when loading or saving fails.
    private(set) var errorMessage: String?
    private(set) var isSaving = false

    private let home: any HomeRepository
    private let tasks: any TaskRepository
    private let dates: any LogicalDateProvider
    private var viewer: ProfileID?
    private var record: TaskRecord?

    public init(_ mode: Mode, home: any HomeRepository, tasks: any TaskRepository, dates: any LogicalDateProvider) {
        self.mode = mode
        self.home = home
        self.tasks = tasks
        self.dates = dates
    }

    var isNew: Bool { mode == .new }
    var slotOrder: [SlotID] { slots.map(\.id) }
    var scope: Scope? { viewer.map { .personal($0) } }

    /// Field errors for the form as it is. Save is off while there are any.
    var errors: [TaskForm.Field: String] {
        guard let form, let today, let scope else { return [:] }
        return form.errors(today: today, scope: scope, slotOrder: slotOrder)
    }

    var canSave: Bool { form != nil && errors.isEmpty && !isSaving }
    var hasChanges: Bool { form != original }

    // MARK: Loading

    func load() async {
        guard form == nil else { return }
        do {
            let current = try await home.bootstrap()
            viewer = current.profile.id
            let today = try await dates.logicalDate(for: current.profile)
            self.today = today
            slots = try await Self.first(home.observeSlots(household: current.household.id))
                .filter { !$0.isArchived }
                .sorted { ($0.isAnytime ? 1 : 0, $0.sortOrder, $0.id.rawValue) < ($1.isAnytime ? 1 : 0, $1.sortOrder, $1.id.rawValue) }
            switch mode {
            case .new:
                form = TaskForm(today: today, slot: slots.first(where: \.isAnytime)?.id ?? slots.first?.id)
            case .edit(let id):
                guard let record = try await tasks.record(of: id),
                      let version = RecurrenceEngine(record: record, today: today).version(on: today)
                else {
                    errorMessage = L("This task can’t be found.")
                    return
                }
                self.record = record
                let hasHistory = record.actions.contains { !$0.isRevoked && $0.kind.isResolving }
                form = TaskForm(task: record.task, version: version, hasHistory: hasHistory, today: today)
            }
            original = form
        } catch {
            errorMessage = L("Couldn’t open the task.")
        }
    }

    // MARK: Saving

    /// Writes the task. Returns whether it saved, so the sheet can close.
    func save() async -> Bool {
        guard canSave, let form, let today, let viewer, let scope else { return false }
        isSaving = true
        defer { isSaving = false }
        let rule = form.draft(today: today, slotOrder: slotOrder)
        do {
            switch mode {
            case .new:
                try await tasks.createTask(
                    TaskDraft(scope: scope, title: form.trimmedTitle, notes: form.trimmedNotes, icon: form.icon, createdByProfileId: viewer),
                    firstVersion: rule,
                    today: today
                )
            case .edit:
                guard let record else { return false }
                var task = record.task
                task.title = form.trimmedTitle
                task.notes = form.trimmedNotes
                task.icon = form.icon
                if task != record.task {
                    try await tasks.updateTask(task)
                }
                if let version = RuleEdit.version(for: rule, record: record, today: today) {
                    try await tasks.saveVersion(version, for: task.id, today: today)
                }
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = L("Couldn’t save the task. Try again.")
            return false
        }
    }

    /// Hides the task and keeps its history (§2.6). Returns whether it archived.
    func archive() async -> Bool {
        guard case .edit(let id) = mode else { return false }
        do {
            try await tasks.archiveTask(id)
            return true
        } catch {
            errorMessage = L("Couldn’t archive the task. Try again.")
            return false
        }
    }

    private static func first<Value>(_ stream: AsyncThrowingStream<Value, Error>) async throws -> Value {
        for try await value in stream { return value }
        throw CancellationError()
    }
}

extension TodayModel {
    /// An editor over the same repositories, for **+**, *Add a task*, and *Edit*.
    public func editor(_ mode: TaskEditorModel.Mode) -> TaskEditorModel {
        TaskEditorModel(mode, home: home, tasks: tasks, dates: dates)
    }
}
