import Domain
import Foundation
import Observation

/// The Tasks tab (design §6): every task with its schedule and stat, archived ones in their own section.
/// It knows the Domain protocols only (architecture §3).
@MainActor @Observable
public final class TasksModel {
    public enum Content: Equatable {
        case loading
        /// "Nothing here yet."
        case noTasks
        case tasks
    }

    struct Row: Hashable, Identifiable, Sendable {
        var task: TaskDefinition
        /// Nil if the task has no version in effect today.
        var schedule: String?
        var stat: TaskStat?
        var id: TaskID { task.id }
    }

    private(set) var active: [Row] = []
    private(set) var archived: [Row] = []
    private(set) var content: Content = .loading
    /// One plain line when loading fails.
    private(set) var errorMessage: String?

    let home: any HomeRepository
    let tasks: any TaskRepository
    let actions: any ActionRepository
    let dates: any LogicalDateProvider

    private var viewer: ProfileID?
    private var records: [TaskRecord]?
    private var slots: [Slot] = []
    private var today: LogicalDate?
    /// Bumped on every input, so a slow rebuild never overwrites a newer one.
    private var generation = 0

    public init(home: any HomeRepository, tasks: any TaskRepository, actions: any ActionRepository, dates: any LogicalDateProvider) {
        self.home = home
        self.tasks = tasks
        self.actions = actions
        self.dates = dates
    }

    // MARK: Loading

    /// Runs for as long as the list is on screen: follows the logical date, the tasks, and the slots.
    public func start() async {
        do {
            let current = try await home.bootstrap()
            let viewer = current.profile.id
            self.viewer = viewer
            let follows = [
                Task { [weak self, tasks] in
                    do {
                        for try await records in tasks.observeTaskRecords(viewer: viewer, household: current.household.id) {
                            self?.records = records
                            await self?.rebuild()
                        }
                    } catch is CancellationError {
                    } catch { self?.failedToLoad() }
                },
                Task { [weak self, home] in
                    do {
                        for try await slots in home.observeSlots(household: current.household.id) {
                            self?.slots = slots
                            await self?.rebuild()
                        }
                    } catch is CancellationError {
                    } catch { self?.failedToLoad() }
                },
            ]
            defer { follows.forEach { $0.cancel() } }
            for try await date in dates.observeLogicalDate(for: viewer) {
                today = date
                await rebuild()
            }
        } catch is CancellationError {
        } catch {
            failedToLoad()
        }
    }

    private func failedToLoad() {
        errorMessage = L("Couldn’t load your tasks.")
    }

    /// Works out the rows off the main thread: a streak can read a task's whole history (architecture §4.1).
    private func rebuild() async {
        guard let records, let today, let viewer else { return }
        generation += 1
        let current = generation
        let rows = await Self.rows(records, slots: slots, today: today, viewer: viewer)
        guard current == generation else { return }
        active = rows.filter { !$0.task.isArchived }
        archived = rows.filter(\.task.isArchived)
        content = rows.isEmpty ? .noTasks : .tasks
    }

    @concurrent
    nonisolated static func rows(_ records: [TaskRecord], slots: [Slot], today: LogicalDate, viewer: ProfileID) async -> [Row] {
        records.map { record in
            let engine = RecurrenceEngine(record: record, today: today)
            return Row(
                task: record.task,
                schedule: engine.version(on: today).map { TasksCopy.schedule($0, slots: slots) },
                stat: engine.stat(for: TaskDetailModel.assignee(engine, viewer: viewer))
            )
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    // MARK: Navigation

    /// An editor over the same repositories, for **+**.
    func editor(_ mode: TaskEditorModel.Mode) -> TaskEditorModel {
        TaskEditorModel(mode, home: home, tasks: tasks, dates: dates)
    }

    func detail(_ id: TaskID) -> TaskDetailModel {
        TaskDetailModel(id, home: home, tasks: tasks, actions: actions, dates: dates)
    }
}
