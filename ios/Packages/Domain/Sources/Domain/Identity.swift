// Who uses the app and where (domain model §2.1–§2.3). Storage-only fields (timestamps, `deletedAt`,
// leaver snapshots) stay in Data, like the other entities.

/// Domain model §2.2: the identity. Nicknames only (S4).
public struct Profile: Hashable, Sendable {
    public var id: ProfileID
    public var displayName: String
    public var avatarEmoji: String?
    public var avatarColor: String?
    /// Minutes after midnight when this profile's logical day starts (FR-19). Default 300, 05:00.
    public var dayStartMinutes: Int

    public static let defaultDayStartMinutes = 300

    public init(
        id: ProfileID, displayName: String, avatarEmoji: String? = nil, avatarColor: String? = nil,
        dayStartMinutes: Int = Profile.defaultDayStartMinutes
    ) {
        self.id = id
        self.displayName = displayName
        self.avatarEmoji = avatarEmoji
        self.avatarColor = avatarColor
        self.dayStartMinutes = dayStartMinutes
    }
}

/// Domain model §2.1. A solo user is in a household of one (DM-01).
public struct Household: Hashable, Sendable {
    public var id: HouseholdID
    public var name: String

    public init(id: HouseholdID, name: String) {
        self.id = id
        self.name = name
    }
}

/// What a membership allows in its household (§2.3).
public enum Capability: String, CaseIterable, Hashable, Sendable {
    case manageHouseholdTasks
    case manageMembers
    case actForOthers
    case manageRewards
}

public enum MembershipTag {}
public typealias MembershipID = EntityID<MembershipTag>

/// Domain model §2.3: a profile's place in one household.
public struct Membership: Hashable, Sendable {
    public var id: MembershipID
    public var profileId: ProfileID
    public var householdId: HouseholdID
    public var capabilities: Set<Capability>
    /// `leftAt` is null. At most one open membership per profile (invariant 1).
    public var isOpen: Bool

    public init(id: MembershipID, profileId: ProfileID, householdId: HouseholdID, capabilities: Set<Capability>, isOpen: Bool = true) {
        self.id = id
        self.profileId = profileId
        self.householdId = householdId
        self.capabilities = capabilities
        self.isOpen = isOpen
    }
}

/// The profile this device acts as, and the household of its open membership.
public struct Home: Hashable, Sendable {
    public var profile: Profile
    public var household: Household

    public init(profile: Profile, household: Household) {
        self.profile = profile
        self.household = household
    }
}
