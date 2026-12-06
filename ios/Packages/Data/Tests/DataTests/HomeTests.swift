@testable import Data
import Domain
import Testing

@Suite struct HomeTests {
    @Test func bootstrapCreatesAHouseholdOfOne() async throws {
        try await TestStore.with { store in
            let home = try await store.home.bootstrap()
            #expect(home.profile.dayStartMinutes == 300)
            #expect(home.household.name == "Home")

            let slots = try await store.home.observeSlots(household: home.household.id).first()
            #expect(slots.map(\.name) == ["Morning", "Afternoon", "Evening", "Anytime"])
            #expect(slots.filter(\.isAnytime).map(\.name) == ["Anytime"])

            let capabilities = try await store.db.get(
                sql: "SELECT capabilities FROM memberships WHERE profile_id = ? AND left_at IS NULL", parameters: [home.profile.id.rawValue]
            ) { try Stored.capabilities($0.getStringOptional(index: 0)) }
            #expect(capabilities == Set(Capability.allCases))
        }
    }

    @Test func bootstrapIsIdempotentAcrossRelaunches() async throws {
        try await TestStore.with { store in
            let first = try await store.home.bootstrap()
            #expect(try await store.home.bootstrap() == first)

            let relaunched = try await store.reopened()
            #expect(try await relaunched.home.bootstrap() == first)
            #expect(try await relaunched.count("profiles") == 1)
            #expect(try await relaunched.count("households") == 1)
            #expect(try await relaunched.count("memberships") == 1)
            #expect(try await relaunched.count("slots") == 4)
            try await relaunched.db.close()
        }
    }

    @Test func slotsCanBeAddedRenamedReorderedAndRemoved() async throws {
        try await TestStore.with { store in
            let household = try await store.home.bootstrap().household.id
            let added = try await store.home.addSlot(named: "  Bedtime ", household: household)
            var slots = try await store.home.observeSlots(household: household).first()
            #expect(slots.map(\.name) == ["Morning", "Afternoon", "Evening", "Bedtime", "Anytime"])

            try await store.home.renameSlot(added, to: "Night")
            let (morning, evening) = (slots[0].id, slots[2].id)
            try await store.home.reorderSlots([evening, added, slots[1].id, morning], household: household)
            slots = try await store.home.observeSlots(household: household).first()
            #expect(slots.map(\.name) == ["Evening", "Night", "Afternoon", "Morning", "Anytime"])
            #expect(slots.map(\.sortOrder) == [0, 1, 2, 3, 4])

            // Removing archives: the slot stays readable, so its lanes show under Anytime (DM-19).
            try await store.home.archiveSlot(added)
            slots = try await store.home.observeSlots(household: household).first()
            #expect(slots.first { $0.id == added }?.isArchived == true)
            // The reorder now lists only active slots.
            await #expect(throws: RepositoryError.slotOrderMismatch) {
                try await store.home.reorderSlots([evening, added, slots[2].id, morning], household: household)
            }
        }
    }

    @Test func anytimeCantBeRemoved() async throws {
        try await TestStore.with { store in
            let household = try await store.home.bootstrap().household.id
            let anytime = try #require(try await store.home.observeSlots(household: household).first().first(where: \.isAnytime))
            await #expect(throws: RepositoryError.anytimeSlotIsPermanent) { try await store.home.archiveSlot(anytime.id) }
            await #expect(throws: RepositoryError.emptyName) { try await store.home.renameSlot(anytime.id, to: " ") }
            await #expect(throws: RepositoryError.notFound) { try await store.home.renameSlot("missing", to: "X") }
        }
    }

    @Test func dayStartCanBeChanged() async throws {
        try await TestStore.with { store in
            let profile = try await store.home.bootstrap().profile
            try await store.home.setDayStart(120, for: profile.id)
            #expect(try await store.home.observeProfile(profile.id).first()?.dayStartMinutes == 120)
            await #expect(throws: RepositoryError.invalidDayStart) { try await store.home.setDayStart(1440, for: profile.id) }
            await #expect(throws: RepositoryError.notFound) { try await store.home.setDayStart(60, for: "missing") }
        }
    }
}

extension AsyncThrowingStream {
    /// The first value, for observations that always emit at once.
    func first() async throws -> Element {
        for try await value in self { return value }
        throw CancellationError()
    }
}
