import Domain
import Foundation
import Observation

/// One week of the history grid: Sunday to Saturday (DM-23).
struct HistoryWeek: Hashable, Sendable {
    var start: LogicalDate
    var days: [HistoryDay]
}

struct HistoryDay: Hashable, Sendable {
    var date: LogicalDate
    var mark: HistoryMark
    /// After today: drawn empty and left out for VoiceOver.
    var isFuture: Bool
    /// Inside the backfill window (DM-07). VoiceOver reads it as its own element (design §6).
    var isInWindow: Bool
    /// What Done, Skip, or Undo on this day acts on. Empty when there's nothing to backfill (DM-32).
    var targets: [BackfillTarget]
}

/// A task's detail (design §6): its stat, the last 16 weeks, its recent actions, and backfill.
/// It knows the Domain protocols only (architecture §3).
@MainActor @Observable
public final class TaskDetailModel {
    /// How many weeks the grid shows.
    static let weekCount = 16
    /// How many actions Recent lists.
    static let recentCount = 20

    public let taskId: TaskID
    private(set) var record: TaskRecord?
    private(set) var today: LogicalDate?
    /// The household's slots, archived ones included, so old actions still have a slot name.
    private(set) var slots: [Slot] = []
    /// The task was deleted, or never existed.
    private(set) var isMissing = false
    /// One plain line when loading or saving fails.
    private(set) var errorMessage: String?

    private(set) var stat: TaskStat?
    private(set) var schedule: String?
    private(set) var weeks: [HistoryWeek] = []
    private(set) var recent: [OccurrenceAction] = []

    let home: any HomeRepository
    let tasks: any TaskRepository
    let actions: any ActionRepository
    let dates: any LogicalDateProvider
    private var viewer: ProfileID?

    public init(_ taskId: TaskID, home: any HomeRepository, tasks: any TaskRepository, actions: any ActionRepository, dates: any LogicalDateProvider) {
        self.taskId = taskId
        self.home = home
        self.tasks = tasks
        self.actions = actions
        self.dates = dates
    }

    var title: String { record?.task.title ?? "" }
    var isArchived: Bool { record?.task.isArchived == true }
    /// Whether Recent names the slot: only when the task has used more than one.
    var namesSlots: Bool { Set(record?.versions.flatMap(\.slotIds) ?? []).count > 1 }

    func slotName(_ id: SlotID) -> String? {
        slots.first { $0.id == id }?.name
    }

    // MARK: Loading

    /// Runs for as long as the screen is on: follows the logical date, the task, and the slots.
    func start() async {
        do {
            let current = try await home.bootstrap()
            viewer = current.profile.id
            let follows = [
                Task { [weak self, tasks, taskId] in
                    do {
                        for try await record in tasks.observeRecord(of: taskId) { self?.apply(record: record) }
                    } catch is CancellationError {
                    } catch { self?.failedToLoad() }
                },
                Task { [weak self, home] in
                    do {
                        for try await slots in home.observeSlots(household: current.household.id) { self?.apply(slots: slots) }
                    } catch is CancellationError {
                    } catch { self?.failedToLoad() }
                },
            ]
            defer { follows.forEach { $0.cancel() } }
            for try await date in dates.observeLogicalDate(for: current.profile.id) {
                today = date
                rebuild()
            }
        } catch is CancellationError {
        } catch {
            failedToLoad()
        }
    }

    private func apply(record: TaskRecord?) {
        self.record = record
        isMissing = record == nil
        rebuild()
    }

    private func apply(slots: [Slot]) {
        self.slots = slots
        rebuild()
    }

    private func failedToLoad() {
        errorMessage = L("Couldn’t load this task.")
    }

    /// Works out everything the screen shows from the task, the slots, and the date.
    func rebuild() {
        guard let record, let today, let viewer else { return }
        let engine = RecurrenceEngine(record: record, today: today)
        let assignee = Self.assignee(engine, viewer: viewer)
        stat = engine.stat(for: assignee)
        schedule = engine.version(on: today).map { TasksCopy.schedule($0, slots: slots) }
        recent = record.recentActions(limit: Self.recentCount)

        let windowStart = today - BackfillWindow.days
        let firstWeek = today.startOfWeek - 7 * (Self.weekCount - 1)
        weeks = (0..<Self.weekCount).map { week in
            let start = firstWeek + 7 * week
            return HistoryWeek(start: start, days: (0..<7).map { offset in
                let date = start + offset
                return HistoryDay(
                    date: date,
                    mark: engine.historyMark(on: date, for: assignee),
                    isFuture: date > today,
                    isInWindow: date >= windowStart && date <= today,
                    targets: engine.backfillTargets(on: date, for: assignee)
                )
            })
        }
    }

    /// The viewer's lane: the shared one for an `anyOf` task, else their own.
    nonisolated static func assignee(_ engine: RecurrenceEngine, viewer: ProfileID) -> LaneAssignee {
        if case .anyOf = engine.version(on: engine.today)?.assignment { return .shared }
        return .profile(viewer)
    }

    // MARK: Backfill (design §6)

    /// Done or Skip on a day in the window, for that day (DM-30).
    func backfill(_ target: BackfillTarget, _ kind: ActionKind) async {
        guard kind.isResolving, target.resolution == .open, let viewer, let today else { return }
        let draft = ActionDraft(
            taskId: taskId, kind: kind, slotId: target.lane.slotId, assigneeProfileId: target.lane.assignee.profile,
            occurrenceDate: target.occurrenceDate, actedOn: target.actedOn, actorProfileId: viewer
        )
        do {
            try await actions.record(draft, today: today)
            errorMessage = nil
        } catch {
            errorMessage = L("Couldn’t save that. Try again.")
        }
    }

    /// Revokes every action behind the day's done or skipped state, both ticks if two were recorded (C1).
    func undo(_ target: BackfillTarget) async {
        guard let viewer else { return }
        do {
            for action in target.actions {
                try await actions.revoke(action.id, by: viewer)
            }
            errorMessage = nil
        } catch {
            errorMessage = L("Couldn’t save that. Try again.")
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    /// The editor for this task.
    func editor() -> TaskEditorModel {
        TaskEditorModel(.edit(taskId), home: home, tasks: tasks, dates: dates)
    }
}

extension TodayModel {
    /// A task's detail over the same repositories, for a tap on a row and *History*.
    public func detail(_ id: TaskID) -> TaskDetailModel {
        TaskDetailModel(id, home: home, tasks: tasks, actions: actions, dates: dates)
    }
}
