import Domain

/// The task editor's state (design §5), and its conversion to and from a rule. Pure, so tests cover every kind and
/// pattern without a view.
struct TaskForm: Equatable {
    /// How often a repeating task comes back.
    enum Unit: Hashable, CaseIterable { case day, week, month }
    /// A monthly task lands on a day of the month, or on the nth weekday.
    enum MonthMode: Hashable { case day, weekday }

    enum Field: Hashable { case title, repeats, slots }

    var title = ""
    var notes = ""
    var icon: String?

    var anchor: Anchor = .fixed
    var missPolicy: MissPolicy = .markMissed
    /// A to-do: the `once` pattern.
    var isOnce = false
    var dueDate: LogicalDate?
    var unit: Unit = .day
    var every = 1
    var weekdays: Set<Weekday> = []
    var monthMode: MonthMode = .day
    var monthDay = 1
    var ordinal: WeekdayOrdinal = .first
    var ordinalWeekday: Weekday = .saturday
    /// Belongs to the pattern (§5.1): it sets which days an every-N rule lands on. Kept through edits.
    var start: LogicalDate
    var slotIds: Set<SlotID> = []

    /// Floating: the seed of the version being edited, kept unless "last done" is set.
    var seed: LogicalDate?
    /// Floating: "When did you last do it?", which sets the seed to that date plus the interval (§2.7).
    var lastDone: LogicalDate?
    /// Whether to ask "When did you last do it?": only while the task has no completion or skip, since after that
    /// the engine counts from them (§5.5).
    var asksLastDone = true

    /// A new task: a Habit, daily, in `slot`.
    init(today: LogicalDate, slot: SlotID?) {
        start = today
        weekdays = [today.weekday]
        monthDay = today.day
        ordinalWeekday = today.weekday
        slotIds = slot.map { [$0] } ?? []
        apply(.habit, today: today)
    }

    /// An existing task, as its version in effect today has it.
    init(task: TaskDefinition, version: RuleVersion, hasHistory: Bool, today: LogicalDate) {
        self.init(today: today, slot: nil)
        title = task.title
        notes = task.notes ?? ""
        icon = task.icon
        anchor = version.anchor
        missPolicy = version.missPolicy
        slotIds = Set(version.slotIds)
        seed = version.floatingSeed
        asksLastDone = !hasHistory
        isOnce = false
        switch version.pattern {
        case .once(let date):
            isOnce = true
            dueDate = date
        case .days(let every, let start):
            (unit, self.every, self.start) = (.day, every, start)
        case .weeks(let every, let days, let start):
            (unit, self.every, self.start) = (.week, every, start)
            if !days.isEmpty { weekdays = days }
        case .months(let every, let monthDay, let start):
            (unit, self.every, self.start) = (.month, every, start)
            switch monthDay {
            case .day(let k)?: (monthMode, self.monthDay) = (.day, k)
            case .weekday(let ordinal, let weekday)?: (monthMode, self.ordinal, ordinalWeekday) = (.weekday, ordinal, weekday)
            case nil: break
            }
        }
    }

    // MARK: Kind (§5.6)

    /// The preset the form matches, or nil for Custom. Kinds are UI names only.
    var kind: Preset? {
        Preset.allCases.first { $0.anchor == anchor && $0.missPolicy == missPolicy && $0.isOnce == isOnce }
    }

    var isFloating: Bool { anchor == .floating }

    /// Prefills the anchor and the miss policy. The repeat is prefilled from the kind's example in §5.6 when the old
    /// one doesn't fit (a to-do has no repeat) or is still the old kind's own default; a repeat the user set stays.
    /// A floating task keeps only the first of its slots (DM-04).
    mutating func apply(_ preset: Preset, today: LogicalDate, slotOrder: [SlotID] = []) {
        let fits = preset.isOnce == isOnce && preset.anchor == anchor
        let untouched = kind.map { Self.defaultRepeat($0) == Repeat(unit: unit, every: every) } ?? false
        anchor = preset.anchor
        missPolicy = preset.missPolicy
        isOnce = preset.isOnce
        if preset.anchor == .floating, slotIds.count > 1 {
            let first = slotOrder.first(where: slotIds.contains) ?? slotIds.sorted { $0.rawValue < $1.rawValue }[0]
            slotIds = [first]
        }
        guard !fits || untouched else { return }
        if let repeating = Self.defaultRepeat(preset) {
            (unit, every) = (repeating.unit, repeating.every)
            if unit == .week, weekdays.isEmpty { weekdays = [today.weekday] }
        } else {
            dueDate = nil
        }
    }

    struct Repeat: Equatable {
        var unit: Unit
        var every: Int
    }

    /// The repeat of each kind's example in §5.6. Nil for a to-do.
    static func defaultRepeat(_ preset: Preset) -> Repeat? {
        switch preset {
        case .habit, .niceToDo: Repeat(unit: .day, every: 1)
        case .routineChore: Repeat(unit: .week, every: 1)
        case .everySoOften: Repeat(unit: .day, every: 7)
        case .toDo: nil
        }
    }

    /// Floating tasks are always carried over (DM-04).
    mutating func setMissPolicy(_ policy: MissPolicy) {
        guard !isFloating else { return }
        missPolicy = policy
    }

    /// Floating tasks have exactly one slot (DM-04): picking one replaces the other.
    mutating func toggle(_ slot: SlotID) {
        if slotIds.contains(slot) {
            slotIds.remove(slot)
        } else if isFloating {
            slotIds = [slot]
        } else {
            slotIds.insert(slot)
        }
    }

    // MARK: To a rule

    var pattern: Pattern {
        if isOnce { return .once(date: dueDate) }
        switch (unit, isFloating) {
        case (.day, _): return .days(every: every, start: start)
        case (.week, true): return .weeks(every: every, on: [], start: start)
        case (.week, false): return .weeks(every: every, on: weekdays, start: start)
        case (.month, true): return .months(every: every, on: nil, start: start)
        case (.month, false):
            let on: MonthDay = monthMode == .day ? .day(monthDay) : .weekday(ordinal, ordinalWeekday)
            return .months(every: every, on: on, start: start)
        }
    }

    /// The day after "last done" by one interval: the first due date (§2.7).
    func seed(lastDone: LogicalDate) -> LogicalDate {
        switch unit {
        case .day: lastDone + every
        case .week: lastDone + 7 * every
        case .month: lastDone.adding(months: every)
        }
    }

    /// "Last done" as the form shows it: what was picked, or one interval before the seed.
    func shownLastDone(today: LogicalDate) -> LogicalDate {
        if let lastDone { return lastDone }
        let due = seed ?? today
        return switch unit {
        case .day: due - every
        case .week: due - 7 * every
        case .month: due.adding(months: -every)
        }
    }

    /// The rule, effective today, with the slots in the household's order. A new floating task is due today
    /// unless "last done" says otherwise (§2.7).
    func draft(today: LogicalDate, slotOrder: [SlotID]) -> RuleDraft {
        let floatingSeed: LogicalDate? = isFloating && !isOnce ? (lastDone.map(seed(lastDone:)) ?? seed ?? today) : nil
        return RuleDraft(
            effectiveFrom: today,
            anchor: isOnce ? .fixed : anchor,
            pattern: pattern,
            slotIds: slotOrder.filter(slotIds.contains) + slotIds.filter { !slotOrder.contains($0) }.sorted { $0.rawValue < $1.rawValue },
            missPolicy: isFloating ? .carryOver : missPolicy,
            assignment: .personal,
            floatingSeed: floatingSeed
        )
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedNotes: String? {
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.isEmpty ? nil : notes
    }

    // MARK: Validation

    /// Each field's problem, in plain words (design §5: shown under the field, never in warning colours).
    func errors(today: LogicalDate, scope: Scope, slotOrder: [SlotID]) -> [Field: String] {
        var errors: [Field: String] = [:]
        if trimmedTitle.isEmpty { errors[.title] = L("Add a title.") }
        let rule = draft(today: today, slotOrder: slotOrder)
        let version = RuleVersion(
            id: "draft", taskId: "draft", effectiveFrom: rule.effectiveFrom, anchor: rule.anchor, pattern: rule.pattern,
            slotIds: rule.slotIds, missPolicy: rule.missPolicy, assignment: rule.assignment, floatingSeed: rule.floatingSeed
        )
        for error in version.validate(scope: scope, today: today) {
            switch error {
            case .noSlots: errors[.slots] = L("Pick a slot.")
            case .floatingNeedsOneSlot: errors[.slots] = L("Pick one slot.")
            case .noWeekdays: errors[.repeats] = L("Pick at least one day.")
            case .onceDateBeforeEffectiveFrom: errors[.repeats] = L("Pick today or a later date.")
            case .intervalMustBePositive: errors[.repeats] = L("Repeat at least every 1.")
            case .invalidMonthDay, .missingMonthDay: errors[.repeats] = L("Pick a day of the month.")
            default: errors[.repeats] = errors[.repeats] ?? L("This repeat can’t be saved.")
            }
        }
        return errors
    }
}
