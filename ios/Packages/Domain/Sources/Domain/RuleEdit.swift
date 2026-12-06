/// What the task editor writes when a rule is edited (domain model §2.7, §5.10, FR-18).
public enum RuleEdit {
    /// The version to save for an edit made on `today`, or nil if the rule is unchanged from today's version.
    ///
    /// `draft` is the rule as the editor shows it, effective `today`, with no `slotMap`. The result is the same
    /// draft with a `slotMap` when the edit moves a lane (DM-25, DM-28): exactly one slot left and exactly one
    /// arrived, compared with the slots before today's edits. A second edit on the same day rewrites the same row
    /// (C5), so comparing with the slots before today composes the moves: Evening → Morning, then Morning →
    /// Afternoon, gives `[Evening: Afternoon]`, and moving back to Evening gives no map.
    public static func version(for draft: RuleDraft, record: TaskRecord, today: LogicalDate) -> RuleDraft? {
        let engine = RecurrenceEngine(record: record, today: today)
        if let current = engine.version(on: today), isUnchanged(current, draft) { return nil }

        var result = draft
        result.slotMap = nil
        guard let before = slotsBeforeToday(engine, today: today) else { return result }
        let removed = before.filter { !draft.slotIds.contains($0) }
        let added = draft.slotIds.filter { !before.contains($0) }
        if removed.count == 1, added.count == 1 {
            result.slotMap = [removed[0]: added[0]]
        }
        return result
    }

    static func isUnchanged(_ version: RuleVersion, _ draft: RuleDraft) -> Bool {
        version.anchor == draft.anchor
            && version.pattern == draft.pattern
            && version.slotIds == draft.slotIds
            && version.missPolicy == draft.missPolicy
            && version.assignment == draft.assignment
            && version.floatingSeed == draft.floatingSeed
    }

    /// The slots as they were before today's edits: those of the latest version before today. For a task created
    /// today, those of today's version with its own moves undone.
    static func slotsBeforeToday(_ engine: RecurrenceEngine, today: LogicalDate) -> [SlotID]? {
        if let base = engine.versions.last(where: { $0.effectiveFrom < today }) {
            return base.slotIds
        }
        guard let todays = engine.versions.first(where: { $0.effectiveFrom == today }) else { return nil }
        let undo = Dictionary((todays.slotMap ?? [:]).map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return todays.slotIds.map { undo[$0] ?? $0 }
    }
}
