import Domain
import Foundation
import PowerSync

/// `HomeRepository` and `ProfileRepository` over the local database.
public struct LocalHomeRepository: HomeRepository, ProfileRepository {
    let db: any PowerSyncDatabaseProtocol
    let clock: DeviceClock

    public init(db: any PowerSyncDatabaseProtocol, clock: DeviceClock = .system) {
        self.db = db
        self.clock = clock
    }

    /// The defaults for a new household of one (FR-01, §2.1, §2.5).
    static let defaultHouseholdName = "Home"
    /// P1 has no profile screen, so the local profile starts with a placeholder name.
    static let defaultProfileName = "Me"
    static let defaultSlotNames = ["Morning", "Afternoon", "Evening"]
    static let anytimeSlotName = "Anytime"

    // MARK: HomeRepository

    public func bootstrap() async throws -> Home {
        let now = Stored.instant(clock.now())
        return try await db.writeTransaction { tx in
            if let home = try Self.currentHome(tx) { return home }

            let profile = Profile(id: ProfileID(rawValue: Stored.newID()), displayName: Self.defaultProfileName)
            let household = Household(id: HouseholdID(rawValue: Stored.newID()), name: Self.defaultHouseholdName)
            try tx.execute(
                sql: "INSERT INTO profiles (id, display_name, day_start_minutes, created_at) VALUES (?, ?, ?, ?)",
                parameters: [profile.id.rawValue, profile.displayName, profile.dayStartMinutes, now]
            )
            try tx.execute(
                sql: "INSERT INTO households (id, name, created_by_profile_id, created_at) VALUES (?, ?, ?, ?)",
                parameters: [household.id.rawValue, household.name, profile.id.rawValue, now]
            )
            // Create gives every capability (§3.1).
            try tx.execute(
                sql: "INSERT INTO memberships (id, profile_id, household_id, capabilities, joined_at) VALUES (?, ?, ?, ?, ?)",
                parameters: [Stored.newID(), profile.id.rawValue, household.id.rawValue, Stored.capabilities(Set(Capability.allCases)), now]
            )
            let slots = Self.defaultSlotNames.map { ($0, false) } + [(Self.anytimeSlotName, true)]
            for (order, (name, isAnytime)) in slots.enumerated() {
                try tx.execute(
                    sql: "INSERT INTO slots (id, household_id, name, sort_order, is_anytime, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    parameters: [Stored.newID(), household.id.rawValue, name, order, isAnytime ? 1 : 0, now]
                )
            }
            return Home(profile: profile, household: household)
        }
    }

    /// The profile this device acts as: the one in `profiles` with an open membership. Other members' profiles
    /// arrive in `household_profiles` from P3, never here (architecture §5.1).
    static func currentHome(_ tx: any ConnectionContext) throws -> Home? {
        try tx.getOptional(
            sql: """
                SELECT p.id, p.display_name, p.avatar_emoji, p.avatar_color, p.day_start_minutes,
                       h.id AS household_id, h.name AS household_name
                FROM memberships m
                JOIN profiles p ON p.id = m.profile_id AND p.deleted_at IS NULL
                JOIN households h ON h.id = m.household_id AND h.deleted_at IS NULL
                WHERE m.left_at IS NULL AND m.deleted_at IS NULL
                ORDER BY m.joined_at, m.id
                LIMIT 1
                """,
            parameters: []
        ) { c -> Mapped<Home> in
            .map("profiles", c) {
                guard case .value(let profile) = Rows.profile(c) else { throw DecodingFailure("Unreadable profile") }
                let household = Household(
                    id: HouseholdID(rawValue: try c.getString(name: "household_id")),
                    name: try c.getStringOptional(name: "household_name") ?? ""
                )
                return Home(profile: profile, household: household)
            }
        }.map { mapped in
            guard case .value(let home) = mapped else { throw DecodingFailure("The local profile or household is unreadable") }
            return home
        }
    }

    public func observeSlots(household: HouseholdID) -> AsyncThrowingStream<[Slot], Error> {
        db.observe(tables: ["slots"]) { tx in try Self.slots(tx, household: household) }
    }

    static func slots(_ tx: any ConnectionContext, household: HouseholdID) throws -> [Slot] {
        try tx.getAll(
            sql: "SELECT \(Rows.slotColumns) FROM slots WHERE household_id = ? AND deleted_at IS NULL ORDER BY sort_order, id",
            parameters: [household.rawValue],
            mapper: Rows.slot
        ).readable()
    }

    @discardableResult
    public func addSlot(named name: String, household: HouseholdID) async throws -> SlotID {
        let name = try Self.validName(name)
        let now = Stored.instant(clock.now())
        return try await db.writeTransaction { tx in
            let id = SlotID(rawValue: Stored.newID())
            let active = try Self.slots(tx, household: household).filter { !$0.isArchived && !$0.isAnytime }
            try tx.execute(
                sql: "INSERT INTO slots (id, household_id, name, sort_order, is_anytime, created_at) VALUES (?, ?, ?, ?, 0, ?)",
                parameters: [id.rawValue, household.rawValue, name, active.count, now]
            )
            try Self.renumber(tx, household: household, order: active.map(\.id) + [id])
            return id
        }
    }

    public func renameSlot(_ id: SlotID, to name: String) async throws {
        let name = try Self.validName(name)
        try await db.writeTransaction { tx in
            try tx.requireRow("slots", id.rawValue)
            try tx.execute(sql: "UPDATE slots SET name = ? WHERE id = ?", parameters: [name, id.rawValue])
        }
    }

    public func reorderSlots(_ ids: [SlotID], household: HouseholdID) async throws {
        try await db.writeTransaction { tx in
            let active = try Self.slots(tx, household: household).filter { !$0.isArchived && !$0.isAnytime }
            guard ids.count == active.count, Set(ids) == Set(active.map(\.id)) else { throw RepositoryError.slotOrderMismatch }
            try Self.renumber(tx, household: household, order: ids)
        }
    }

    public func archiveSlot(_ id: SlotID) async throws {
        let now = Stored.instant(clock.now())
        try await db.writeTransaction { tx in
            let isAnytime = try tx.getOptional(
                sql: "SELECT is_anytime FROM slots WHERE id = ? AND deleted_at IS NULL", parameters: [id.rawValue]
            ) { c in (c.getIntOptional(index: 0) ?? 0) != 0 }
            guard let isAnytime else { throw RepositoryError.notFound }
            if isAnytime { throw RepositoryError.anytimeSlotIsPermanent }
            try tx.execute(
                sql: "UPDATE slots SET archived_at = ? WHERE id = ? AND archived_at IS NULL", parameters: [now, id.rawValue]
            )
        }
    }

    /// Gives the active slots `order` sort orders 0, 1, 2, … and Anytime the next one, so it stays last.
    /// Only rows whose order changes are written, so the queue gets no empty updates.
    static func renumber(_ tx: any ConnectionContext, household: HouseholdID, order: [SlotID]) throws {
        let current = try slots(tx, household: household)
        let anytime = current.filter { $0.isAnytime && !$0.isArchived }.map(\.id)
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0.sortOrder) })
        for (index, id) in (order + anytime).enumerated() where byID[id] != index {
            try tx.execute(sql: "UPDATE slots SET sort_order = ? WHERE id = ?", parameters: [index, id.rawValue])
        }
    }

    static func validName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.emptyName }
        return trimmed
    }

    // MARK: ProfileRepository

    public func observeProfile(_ id: ProfileID) -> AsyncThrowingStream<Profile?, Error> {
        db.observe(tables: ["profiles"]) { tx in
            try tx.getOptional(
                sql: "SELECT \(Rows.profileColumns) FROM profiles WHERE id = ? AND deleted_at IS NULL",
                parameters: [id.rawValue],
                mapper: Rows.profile
            ).flatMap { [$0].readable().first }
        }
    }

    public func setDayStart(_ minutes: Int, for profile: ProfileID) async throws {
        guard (0..<1440).contains(minutes) else { throw RepositoryError.invalidDayStart }
        try await db.writeTransaction { tx in
            try tx.requireRow("profiles", profile.rawValue)
            try tx.execute(sql: "UPDATE profiles SET day_start_minutes = ? WHERE id = ?", parameters: [minutes, profile.rawValue])
        }
    }
}
