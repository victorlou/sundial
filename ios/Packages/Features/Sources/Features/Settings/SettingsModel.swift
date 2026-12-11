import Domain
import Foundation
import Observation

/// Settings (design §7): the household's slots (FR-02), the day start (FR-19), and the version and build.
/// It knows the Domain protocols only (architecture §3).
@MainActor @Observable
public final class SettingsModel {
    /// The version and build, for TestFlight reports. The App target reads them from its bundle.
    public struct AppVersion: Equatable, Sendable {
        public var version: String
        public var build: String

        public init(version: String, build: String) {
            self.version = version
            self.build = build
        }
    }

    /// The active slots other than Anytime, in order.
    private(set) var slots: [Slot] = []
    /// Always last, and it can't be moved or removed (§2.5).
    private(set) var anytime: Slot?
    private(set) var dayStartMinutes: Int?
    /// One plain line when loading or saving fails.
    private(set) var errorMessage: String?
    let appVersion: AppVersion

    private let home: any HomeRepository
    private let profiles: any ProfileRepository
    private var current: Home?

    public init(home: any HomeRepository, profiles: any ProfileRepository, appVersion: AppVersion) {
        self.home = home
        self.profiles = profiles
        self.appVersion = appVersion
    }

    var isLoaded: Bool { current != nil && dayStartMinutes != nil }

    // MARK: Loading

    /// Runs for as long as the screen is on: follows the slots and the profile.
    public func start() async {
        do {
            let current = try await home.bootstrap()
            self.current = current
            let slots = Task { [weak self, home] in
                do {
                    for try await slots in home.observeSlots(household: current.household.id) { self?.apply(slots) }
                } catch is CancellationError {
                } catch { self?.failed(L("Couldn’t load Settings.")) }
            }
            defer { slots.cancel() }
            for try await profile in profiles.observeProfile(current.profile.id) {
                dayStartMinutes = profile?.dayStartMinutes
            }
        } catch is CancellationError {
        } catch {
            failed(L("Couldn’t load Settings."))
        }
    }

    private func apply(_ all: [Slot]) {
        let active = all.filter { !$0.isArchived }.sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
        slots = active.filter { !$0.isAnytime }
        anytime = active.first(where: \.isAnytime)
    }

    private func failed(_ message: String) {
        errorMessage = message
    }

    func dismissError() {
        errorMessage = nil
    }

    // MARK: Slots (FR-02)

    /// Adds a slot after the others, before Anytime. Returns whether it saved.
    @discardableResult
    func addSlot(named name: String) async -> Bool {
        guard let current else { return false }
        guard Self.isValidName(name) else { return blankName() }
        return await save { try await self.home.addSlot(named: name, household: current.household.id) }
    }

    @discardableResult
    func rename(_ slot: Slot, to name: String) async -> Bool {
        guard Self.isValidName(name) else { return blankName() }
        guard name.trimmingCharacters(in: .whitespacesAndNewlines) != slot.name else { return true }
        return await save { try await self.home.renameSlot(slot.id, to: name) }
    }

    /// `List`'s move, over `slots`.
    func move(from source: IndexSet, to destination: Int) async {
        guard let current else { return }
        var order = slots
        order.move(fromOffsets: source, toOffset: destination)
        guard order != slots else { return }
        let before = slots
        // Shown at once, so the row doesn't jump back while the write runs.
        slots = order
        if !(await save { try await self.home.reorderSlots(order.map(\.id), household: current.household.id) }) {
            slots = before
        }
    }

    /// Its lanes keep their history and show under Anytime (DM-19).
    func remove(_ slot: Slot) async {
        await save { try await self.home.archiveSlot(slot.id) }
    }

    /// Whether a name can be saved: not blank.
    static func isValidName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func blankName() -> Bool {
        errorMessage = L("Add a name.")
        return false
    }

    // MARK: Day start (FR-19)

    /// The whole hours the picker offers, plus the current value if it isn't on the hour.
    var dayStartChoices: [Int] {
        let hours = (0..<24).map { $0 * 60 }
        guard let dayStartMinutes, !hours.contains(dayStartMinutes) else { return hours }
        return (hours + [dayStartMinutes]).sorted()
    }

    func setDayStart(_ minutes: Int) async {
        guard let current, minutes != dayStartMinutes else { return }
        await save { try await self.profiles.setDayStart(minutes, for: current.profile.id) }
    }

    // MARK: Saving

    @discardableResult
    private func save(_ write: () async throws -> Void) async -> Bool {
        do {
            try await write()
            errorMessage = nil
            return true
        } catch RepositoryError.emptyName {
            errorMessage = L("Add a name.")
        } catch {
            errorMessage = L("Couldn’t save that. Try again.")
        }
        return false
    }
}
