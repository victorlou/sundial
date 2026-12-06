import Domain
import Foundation
import Observation

/// Today (design §4, domain model §6): the viewer's items for their logical date, and what the row gestures do.
/// It knows the Domain protocols only (architecture §3); the App target passes the Data implementations in.
@MainActor @Observable
public final class TodayModel {
    /// What the screen shows besides the sections.
    public enum Content: Equatable {
        case loading
        /// "Nothing here yet.": the viewer has no tasks.
        case noTasks
        /// "Nothing due today."
        case nothingDue
        case items
    }

    /// A haptic to play (design §8). `id` changes each time, so the same kind twice still plays.
    public struct Feedback: Equatable {
        public enum Kind: Equatable { case success, soft, allDone }
        public let kind: Kind
        let id: Int
    }

    public private(set) var date: LogicalDate?
    /// Non-empty sections in slot order. While an action is held (`holdDuration`), its item keeps its place.
    public private(set) var sections: [TodaySection] = []
    /// Hidden by a snooze, soonest back first.
    public private(set) var snoozed: [TodayItem] = []
    public private(set) var content: Content = .loading
    /// Items Today shows that are done or skipped, out of all it shows (design §4).
    public private(set) var progress: (resolved: Int, total: Int) = (0, 0)
    /// One plain line when loading or saving fails.
    public private(set) var errorMessage: String?
    public private(set) var feedback: Feedback?
    /// Slots collapsed by tapping their header, until the next day. Nil is the section without a slot.
    public private(set) var collapsed: Set<SlotID?> = []

    public var isAllDone: Bool { progress.total > 0 && progress.resolved == progress.total }

    private let home: any HomeRepository
    private let tasks: any TaskRepository
    private let actions: any ActionRepository
    private let dates: any LogicalDateProvider
    /// How long an item stays put after it's ticked or skipped, so the tick is seen and can be undone (design §3).
    private let holdDuration: Duration

    private var viewer: ProfileID?
    private var inputs: TodayInputs?
    /// The display order while an action is held: each slot's lanes, as they were when it was taken.
    private var heldOrder: [SlotID?: [Lane]]?
    private var holdRelease: Task<Void, Never>?
    private var feedbackCount = 0

    public init(
        home: any HomeRepository, tasks: any TaskRepository, actions: any ActionRepository, dates: any LogicalDateProvider,
        holdDuration: Duration = .milliseconds(1500)
    ) {
        self.home = home
        self.tasks = tasks
        self.actions = actions
        self.dates = dates
        self.holdDuration = holdDuration
    }

    // MARK: Loading

    /// Runs for as long as the screen is on: follows the logical date and, for each date, Today's inputs.
    public func start() async {
        do {
            let current = try await home.bootstrap()
            viewer = current.profile.id
            var follow: Task<Void, Never>?
            defer { follow?.cancel() }
            for try await date in dates.observeLogicalDate(for: current.profile.id) {
                follow?.cancel()
                follow = Task { [weak self] in
                    await self?.follow(date: date, household: current.household.id)
                }
            }
        } catch is CancellationError {
        } catch {
            errorMessage = String(localized: "Couldn’t load Today.", bundle: .module)
        }
    }

    private func follow(date: LogicalDate, household: HouseholdID) async {
        guard let viewer else { return }
        do {
            for try await inputs in tasks.observeTodayInputs(viewer: viewer, household: household, date: date) {
                apply(inputs, on: date)
            }
        } catch is CancellationError {
        } catch {
            errorMessage = String(localized: "Couldn’t load Today.", bundle: .module)
        }
    }

    func apply(_ inputs: TodayInputs, on date: LogicalDate) {
        guard let viewer else { return }
        if date != self.date {
            collapsed = []
            releaseHold()
        }
        self.date = date
        self.inputs = inputs
        let built = TodayBuilder.build(viewer: viewer, date: date, tasks: inputs.tasks, slots: inputs.slots, openMembers: inputs.openMembers)
        snoozed = TodayBuilder.snoozed(viewer: viewer, date: date, tasks: inputs.tasks, openMembers: inputs.openMembers)
        let items = built.flatMap(\.items)
        progress = (items.count { $0.resolution != .open }, items.count)
        sections = heldOrder.map { Self.keeping(built, in: $0) } ?? built
        content = if !items.isEmpty { .items }
            else if inputs.tasks.contains(where: { !$0.task.isArchived }) { .nothingDue }
            else { .noTasks }
    }

    /// Orders each section's items as `order` had them; items it doesn't know go after, in their built order.
    static func keeping(_ sections: [TodaySection], in order: [SlotID?: [Lane]]) -> [TodaySection] {
        sections.map { section in
            let known = order[section.slot?.id] ?? []
            let rank = Dictionary(known.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let keys: [Int] = section.items.indices.map { index in rank[section.items[index].lane] ?? known.count + index }
            let sorted: [Int] = section.items.indices.sorted { keys[$0] < keys[$1] }
            return TodaySection(slot: section.slot, items: sorted.map { section.items[$0] })
        }
    }

    private func hold() {
        heldOrder = Dictionary(sections.map { ($0.slot?.id, $0.items.map(\.lane)) }, uniquingKeysWith: { first, _ in first })
        holdRelease?.cancel()
        let duration = holdDuration
        holdRelease = Task { [weak self] in
            guard (try? await Task.sleep(for: duration)) != nil else { return }
            self?.releaseHold()
        }
    }

    /// Lets the held items move to their place in the order (DM-26).
    func releaseHold() {
        holdRelease?.cancel()
        holdRelease = nil
        guard heldOrder != nil else { return }
        heldOrder = nil
        if let inputs, let date { apply(inputs, on: date) }
    }

    // MARK: Actions (design §4)

    /// The circle: Done on an open item, Undo on a done or skipped one (FR-03).
    public func toggle(_ item: TodayItem) async {
        if item.resolution == .open {
            await done(item)
        } else {
            await undo(item)
        }
    }

    public func done(_ item: TodayItem) async {
        guard item.resolution == .open else { return }
        await act(.complete, on: item, feedback: isLastOpen(item) ? .allDone : .success)
    }

    public func skip(_ item: TodayItem) async {
        guard item.resolution == .open else { return }
        await act(.skip, on: item, feedback: isLastOpen(item) ? .allDone : .soft)
    }

    /// Only where the rule allows it (DM-05).
    public func canSnooze(_ item: TodayItem) -> Bool {
        guard item.resolution == .open, let date, let record = record(of: item) else { return false }
        return RecurrenceEngine(record: record, today: date, openMembers: inputs?.openMembers).version(on: date)?.allowsSnooze == true
    }

    /// Hides the item until `days` from today (FR-06).
    public func snooze(_ item: TodayItem, days: Int) async {
        guard days > 0, canSnooze(item), let date else { return }
        await act(.snooze, on: item, snoozeUntil: date + days, feedback: .soft)
    }

    /// Revokes every action behind the item's done or skipped state, both ticks if two were recorded (E6, C1).
    public func undo(_ item: TodayItem) async {
        await revoke(item) { engine in engine.resolvingActions(of: item.lane) }
    }

    /// Revokes the snoozes hiding the item (§5.8).
    public func unsnooze(_ item: TodayItem) async {
        await revoke(item) { engine in engine.activeSnoozes(of: item.lane) }
    }

    public func toggleCollapsed(_ slot: SlotID?) {
        if collapsed.contains(slot) { collapsed.remove(slot) } else { collapsed.insert(slot) }
    }

    public func dismissError() {
        errorMessage = nil
    }

    private func act(_ kind: ActionKind, on item: TodayItem, snoozeUntil: LogicalDate? = nil, feedback kindOfFeedback: Feedback.Kind) async {
        guard let viewer, let date else { return }
        let draft = ActionDraft(
            taskId: item.task.id,
            kind: kind,
            slotId: item.lane.slotId,
            assigneeProfileId: item.lane.assignee.profile,
            occurrenceDate: item.occurrenceDate,
            actedOn: date,
            actorProfileId: viewer,
            snoozeUntil: snoozeUntil
        )
        if kind != .snooze { hold() }
        do {
            try await actions.record(draft, today: date)
            errorMessage = nil
            play(kindOfFeedback)
        } catch {
            errorMessage = String(localized: "Couldn’t save that. Try again.", bundle: .module)
        }
    }

    /// Revokes what `find` returns, read from the task's whole history, not Today's window of it.
    private func revoke(_ item: TodayItem, _ find: (RecurrenceEngine) -> [OccurrenceAction]) async {
        guard let viewer, let date else { return }
        do {
            guard let record = try await tasks.record(of: item.task.id) else { return }
            let found = find(RecurrenceEngine(record: record, today: date, openMembers: inputs?.openMembers))
            if item.snoozedUntil == nil { hold() }
            for action in found {
                try await actions.revoke(action.id, by: viewer)
            }
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "Couldn’t save that. Try again.", bundle: .module)
        }
    }

    private func record(of item: TodayItem) -> TaskRecord? {
        inputs?.tasks.first { $0.task.id == item.task.id }
    }

    /// Whether resolving `item` resolves the last open item Today shows.
    private func isLastOpen(_ item: TodayItem) -> Bool {
        sections.flatMap(\.items).allSatisfy { $0.resolution != .open || $0.lane == item.lane }
    }

    private func play(_ kind: Feedback.Kind) {
        feedbackCount += 1
        feedback = Feedback(kind: kind, id: feedbackCount)
    }
}

extension LaneAssignee {
    /// The action's `assigneeProfileId`: nil for a shared lane.
    var profile: ProfileID? {
        if case .profile(let id) = self { id } else { nil }
    }
}
