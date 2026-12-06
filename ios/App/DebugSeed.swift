#if DEBUG
import Data
import Domain
import Foundation

/// Debug builds only (06 §3): the `-seedExampleTasks` launch argument adds one task per preset, when the profile
/// has no tasks yet, so Today can be tried before the task editor exists.
enum DebugSeed {
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("-seedExampleTasks")
    }

    static func run(_ store: LocalStore) async {
        do {
            let home = try await store.home.bootstrap()
            let me = home.profile.id
            guard try await first(store.tasks.observeTasks(viewer: me, household: home.household.id)).isEmpty else { return }
            let slots = try await first(store.home.observeSlots(household: home.household.id)).filter { !$0.isArchived }
            let today = try await store.dayBoundary.logicalDate(for: home.profile)
            func slot(_ name: String) -> SlotID {
                (slots.first { $0.name == name } ?? slots.first(where: \.isAnytime) ?? slots[0]).id
            }

            let examples: [(String, String?, Preset, Pattern, String, LogicalDate?)] = [
                ("Floss", "mouth", .habit, .days(every: 1, start: today), "Evening", nil),
                ("Water plants", "leaf", .routineChore, .weeks(every: 1, on: [.monday, .thursday], start: today), "Anytime", nil),
                // Due a week ago, so it shows as late.
                ("Change sheets", "bed.double", .everySoOften, .days(every: 7, start: today), "Anytime", today - 7),
                ("Stretch", "figure.flexibility", .niceToDo, .days(every: 1, start: today), "Morning", nil),
                ("Renew passport", nil, .toDo, .once(date: nil), "Anytime", nil),
            ]
            for (title, icon, preset, pattern, slotName, seed) in examples {
                try await store.tasks.createTask(
                    TaskDraft(scope: .personal(me), title: title, icon: icon, createdByProfileId: me),
                    firstVersion: RuleDraft(
                        effectiveFrom: today, anchor: preset.anchor, pattern: pattern, slotIds: [slot(slotName)],
                        missPolicy: preset.missPolicy, assignment: .personal, floatingSeed: seed
                    ),
                    today: today
                )
            }
        } catch {
            print("DebugSeed failed: \(error)")
        }
    }

    private static func first<Value>(_ stream: AsyncThrowingStream<Value, Error>) async throws -> Value {
        for try await value in stream { return value }
        throw CancellationError()
    }
}
#endif
