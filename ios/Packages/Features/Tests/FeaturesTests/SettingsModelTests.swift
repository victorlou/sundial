import Domain
import Foundation
@testable import Features
import Testing

/// Design §7: slots (FR-02), the day start (FR-19), and the version.
@MainActor
@Suite struct SettingsModelTests {
    nonisolated static let version = SettingsModel.AppVersion(version: "0.1.0", build: "7")

    static func settings(_ body: (SettingsModel, FakeStore) async throws -> Void) async rethrows {
        let store = FakeStore([], today: Day.wed)
        let model = SettingsModel(home: store, profiles: store, appVersion: version)
        let task = Task { await model.start() }
        defer { task.cancel() }
        await eventually("Settings to load") { model.isLoaded && !model.slots.isEmpty }
        try await body(model, store)
    }

    @Test func loadsSlotsWithAnytimeApartAndTheDayStart() async {
        await Self.settings { model, _ in
            #expect(model.slots.map(\.name) == ["Morning", "Evening"])
            #expect(model.anytime?.name == "Anytime")
            #expect(model.dayStartMinutes == 300)
            #expect(model.appVersion == Self.version)
        }
    }

    @Test func addsASlotBeforeAnytime() async {
        await Self.settings { model, store in
            #expect(await model.addSlot(named: "Night"))
            await eventually("the new slot") { model.slots.count == 3 }
            #expect(model.slots.map(\.name) == ["Morning", "Evening", "Night"])
            #expect(store.slotLog == ["add Night"])
        }
    }

    @Test func renamesASlotAndSkipsAnUnchangedName() async {
        await Self.settings { model, store in
            let evening = model.slots[1]
            #expect(await model.rename(evening, to: "  Evening "))
            #expect(store.slotLog.isEmpty)
            #expect(await model.rename(evening, to: "Night"))
            await eventually("the new name") { model.slots.last?.name == "Night" }
            #expect(store.slotLog == ["rename \(FakeStore.evening) Night"])
        }
    }

    @Test func reordersWithListsMoveAndKeepsAnytimeOut() async {
        await Self.settings { model, store in
            await model.move(from: [1], to: 0)
            #expect(model.slots.map(\.name) == ["Evening", "Morning"])
            #expect(store.slotLog == ["reorder \(FakeStore.evening),\(FakeStore.morning)"])
            #expect(store.currentSlots.last?.isAnytime == true)
        }
    }

    @Test func aMoveToTheSamePlaceWritesNothing() async {
        await Self.settings { model, store in
            await model.move(from: [0], to: 1)
            #expect(store.slotLog.isEmpty)
        }
    }

    @Test func aFailedMovePutsTheOrderBack() async {
        await Self.settings { model, store in
            store.failsWrites = true
            await model.move(from: [1], to: 0)
            #expect(model.slots.map(\.name) == ["Morning", "Evening"])
            #expect(model.errorMessage != nil)
        }
    }

    @Test func removingArchivesTheSlot() async {
        await Self.settings { model, store in
            await model.remove(model.slots[0])
            await eventually("the slot to go") { model.slots.count == 1 }
            #expect(model.slots.map(\.name) == ["Evening"])
            #expect(store.slotLog == ["archive \(FakeStore.morning)"])
        }
    }

    @Test func setsTheDayStart() async {
        await Self.settings { model, store in
            await model.setDayStart(4 * 60)
            await eventually("the new day start") { model.dayStartMinutes == 240 }
            #expect(store.dayStartMinutes == 240)
        }
    }

    @Test func dayStartChoicesAreWholeHoursPlusAnOddCurrentValue() async {
        await Self.settings { model, _ in
            #expect(model.dayStartChoices.count == 24)
            #expect(model.dayStartChoices.first == 0)
            #expect(model.dayStartChoices.last == 23 * 60)
            await model.setDayStart(270)
            await eventually("the odd day start") { model.dayStartMinutes == 270 }
            #expect(model.dayStartChoices.count == 25)
            #expect(model.dayStartChoices.contains(270))
        }
    }

    @Test func aFailedSaveShowsOneLine() async {
        await Self.settings { model, store in
            store.failsWrites = true
            #expect(!(await model.addSlot(named: "Night")))
            #expect(model.errorMessage == "Couldn’t save that. Try again.")
            model.dismissError()
            #expect(model.errorMessage == nil)
        }
    }

    @Test func aBlankNameWritesNothing() async {
        await Self.settings { model, store in
            #expect(!(await model.addSlot(named: "  ")))
            #expect(!(await model.rename(model.slots[0], to: "")))
            #expect(model.errorMessage == "Add a name.")
            #expect(store.slotLog.isEmpty)
        }
    }
}

@Suite struct SettingsCopyTests {
    static let us = Locale(identifier: "en_US")
    static let uk = Locale(identifier: "en_GB")

    @Test func timesFollowTheLocale() {
        #expect(SettingsCopy.time(300, locale: Self.us) == "5:00\u{202F}AM")
        #expect(SettingsCopy.time(0, locale: Self.us) == "12:00\u{202F}AM")
        #expect(SettingsCopy.time(990, locale: Self.uk) == "16:30")
    }

    @Test func version() {
        #expect(SettingsCopy.version(SettingsModelTests.version, locale: Self.us) == "0.1.0 (7)")
    }

    @Test func removeMessageNamesAnytime() {
        #expect(
            SettingsCopy.removeMessage(anytimeName: "Whenever", locale: Self.us)
                == "Its tasks show under Whenever until you move them. Their history is kept."
        )
    }
}

/// FR-63: the appearance setting.
@Suite struct AppearanceTests {
    @Test func systemIsTheDefaultAndFollowsTheDevice() {
        #expect(Appearance.system.colorScheme == nil)
        #expect(Appearance.light.colorScheme == .light)
        #expect(Appearance.dark.colorScheme == .dark)
    }

    /// The raw values are what `UserDefaults` holds, so a rename would reset everyone's choice.
    @Test func storedValuesDontChange() {
        #expect(Appearance.storageKey == "appearance")
        #expect(Appearance.allCases.map(\.rawValue) == ["system", "light", "dark"])
        #expect(Appearance(rawValue: "sepia") == nil)
    }

    @Test func titles() {
        #expect(Appearance.allCases.map(\.title) == ["System", "Light", "Dark"])
    }
}
