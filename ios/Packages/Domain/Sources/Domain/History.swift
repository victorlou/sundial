// A task's history (FR-20, FR-21, domain model §5.11): how each day reads, what a backfill on a day acts on,
// the stat the task shows, and its recent actions.

/// How one day of a task reads in history (DM-29, DM-30).
public enum HistoryMark: Hashable, Sendable {
    /// Nothing to show: not due, after today, still open today, let go (vanish), carried over, or cleared by a
    /// later tick. A tick shows on the occurrence it targets.
    case none
    /// Every due slot is resolved, and at least one is done.
    case done
    /// At least one slot is done, and another isn't resolved (DM-13).
    case someSlots
    /// Every due slot is skipped.
    case skipped
    /// No slot is done, and at least one is missed (markMissed).
    case missed
}

/// One lane's occurrence on a day in the backfill window: what Done, Skip, or Undo on that day acts on.
/// A day with several slots has one target per slot (DM-31).
public struct BackfillTarget: Hashable, Sendable {
    public var lane: Lane
    /// The occurrence Done or Skip targets: the day itself, for fixed and floating lanes alike (DM-30).
    public var occurrenceDate: LogicalDate
    /// The day Done or Skip counts for: the day itself.
    public var actedOn: LogicalDate
    public var resolution: Resolution
    /// The actions behind a done or skipped target. Undo revokes them all, both ticks if two were recorded (C1).
    public var actions: [OccurrenceAction]

    public init(lane: Lane, occurrenceDate: LogicalDate, actedOn: LogicalDate, resolution: Resolution, actions: [OccurrenceAction]) {
        self.lane = lane
        self.occurrenceDate = occurrenceDate
        self.actedOn = actedOn
        self.resolution = resolution
        self.actions = actions
    }
}

/// The stat a task shows (FR-21, §5.9).
public enum TaskStat: Hashable, Sendable {
    case streak(Int)
    /// The mean gap in days between the last completions.
    case averageInterval(Double)
}

extension RecurrenceEngine {
    /// How `date` reads for `assignee`, grouped across the task's slots like streaks are (DM-13, DM-29).
    /// A fixed day follows the miss policy of the version in effect on it; a floating day shows the completions
    /// and skips acted on it, and is never missed (DM-30).
    public func historyMark(on date: LogicalDate, for assignee: LaneAssignee) -> HistoryMark {
        guard date <= today, let index = versionIndex(on: date) else { return .none }
        let lanes = versionLanes[index].filter { $0.assignee == assignee }

        if versions[index].anchor == .floating {
            let acted = lanes.flatMap { resolving($0) }.filter { $0.actedOn == date }
            if acted.contains(where: { $0.kind == .complete }) { return .done }
            return acted.isEmpty ? .none : .skipped
        }

        let statuses = lanes.filter { generates(index, date, $0) }.map { status(of: $0, on: date) }
        guard !statuses.isEmpty else { return .none }
        let done = statuses.count { $0 == .done }
        let skipped = statuses.count { $0 == .skipped }
        if done + skipped == statuses.count { return done > 0 ? .done : .skipped }
        if done > 0 { return .someSlots }
        return statuses.contains(.missed) ? .missed : .none
    }

    /// What a backfill on `date` can act on for `assignee`, one target per slot, in the version's slot order (DM-31).
    /// Empty outside the backfill window (DM-07), after today, and on a day a fixed task isn't due. A floating
    /// task can be backfilled on any day in the window (DM-32).
    public func backfillTargets(on date: LogicalDate, for assignee: LaneAssignee) -> [BackfillTarget] {
        guard date <= today, date >= today - BackfillWindow.days, let index = versionIndex(on: date) else { return [] }
        let isFloating = versions[index].anchor == .floating
        return versionLanes[index].filter { $0.assignee == assignee }.compactMap { lane in
            guard isFloating || generates(index, date, lane) else { return nil }
            let actions = resolving(lane).filter { isFloating ? $0.actedOn == date : $0.occurrenceDate == date }
            let resolution: Resolution = actions.contains { $0.kind == .complete } ? .done : actions.isEmpty ? .open : .skipped
            return BackfillTarget(lane: lane, occurrenceDate: date, actedOn: date, resolution: resolution, actions: actions)
        }
    }

    /// The task's stat for `assignee`, from today's version (§5.9): a streak for a fixed markMissed task, the
    /// average interval for a floating one. Nil for any other task, and for a floating task with fewer than two
    /// completion dates.
    public func stat(for assignee: LaneAssignee) -> TaskStat? {
        guard let index = versionIndex(on: today) else { return nil }
        let version = versions[index]
        switch (version.anchor, version.missPolicy) {
        case (.floating, _):
            guard let lane = versionLanes[index].first(where: { $0.assignee == assignee }) else { return nil }
            return averageInterval(of: lane).map(TaskStat.averageInterval)
        case (.fixed, .markMissed):
            return .streak(streak(for: assignee))
        case (.fixed, _):
            return nil
        }
    }
}

extension TaskRecord {
    /// The latest actions, newest first, snoozes and undone ones included (FR-20, design §6): by `actedOn`, and on
    /// the same day, later in `actions` first. Data lists a task's actions in the order they were made.
    public func recentActions(limit: Int) -> [OccurrenceAction] {
        let own = actions.enumerated().filter { $0.element.taskId == task.id }
        let newestFirst = own.sorted { a, b in
            a.element.actedOn != b.element.actedOn ? a.element.actedOn > b.element.actedOn : a.offset > b.offset
        }
        return newestFirst.prefix(max(0, limit)).map(\.element)
    }
}
