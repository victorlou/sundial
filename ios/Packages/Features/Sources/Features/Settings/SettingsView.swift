import Domain
import SwiftUI

/// The Settings tab (design §7): a standard grouped list of the slots (FR-02), the day start (FR-19),
/// and the version and build.
public struct SettingsView: View {
    private let model: SettingsModel
    /// The slot being renamed, or a new one when `naming` has no slot.
    @State private var naming: Naming?
    @State private var name = ""
    @State private var removing: Slot?
    /// Shared with `RootView`, which applies it (FR-63).
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system

    public init(model: SettingsModel) {
        self.model = model
    }

    private struct Naming: Identifiable {
        var slot: Slot?
        var id: String { slot?.id.rawValue ?? "new" }
    }

    public var body: some View {
        NavigationStack {
            list
                #if os(iOS)
                .toolbar {
                    if !model.slots.isEmpty {
                        ToolbarItem(placement: .primaryAction) { EditButton() }
                    }
                }
                #endif
        }
        .tint(Palette.accent)
        .alert(naming?.slot == nil ? L("New slot") : L("Rename slot"), isPresented: isNaming, presenting: naming) { naming in
            TextField(L("Name"), text: $name)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) {
                let name = name
                Task {
                    if let slot = naming.slot {
                        await model.rename(slot, to: name)
                    } else {
                        await model.addSlot(named: name)
                    }
                }
            }
            // No `.disabled` here: an alert's buttons keep the state they had when it opened.
            // A blank name comes back as "Add a name." instead.
        }
        .alert(
            String(localized: "Remove \(removing?.name ?? "")?", bundle: .module),
            isPresented: isRemoving, presenting: removing
        ) { slot in
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Remove"), role: .destructive) { Task { await model.remove(slot) } }
        } message: { _ in
            Text(SettingsCopy.removeMessage(anytimeName: model.anytime?.name))
        }
        .task { await model.start() }
    }

    private var isNaming: Binding<Bool> {
        Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    }

    private var isRemoving: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    private func startNaming(_ slot: Slot?) {
        name = slot?.name ?? ""
        naming = Naming(slot: slot)
    }

    private var list: some View {
        List {
            // Newsreader, like the other tabs' titles (design §2).
            Text(L("Settings"))
                .displayFont()
                .foregroundStyle(Palette.label)
                .accessibilityAddTraits(.isHeader)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
                .listRowSeparator(.hidden)
            if let message = model.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryLabel)
                    .listRowBackground(Color.clear)
                    .onTapGesture { model.dismissError() }
            }
            if model.isLoaded {
                slots
                appearanceSection
                day
                about
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }

    private var slots: some View {
        Section {
            ForEach(model.slots, id: \.id) { slot in
                Button(slot.name) { startNaming(slot) }
                    .foregroundStyle(Palette.label)
                    .accessibilityHint(L("Renames the slot."))
                    .swipeActions {
                        // Red like the system's delete, not the app's tint.
                        Button(L("Remove"), role: .destructive) { removing = slot }
                            .tint(.red)
                    }
                    .accessibilityActions {
                        Button(L("Remove")) { removing = slot }
                    }
            }
            .onMove { source, destination in
                Task { await model.move(from: source, to: destination) }
            }
            .onDelete { offsets in
                removing = offsets.first.map { model.slots[$0] }
            }
            .listRowBackground(Palette.surface)
            if let anytime = model.anytime {
                Button(anytime.name) { startNaming(anytime) }
                    .foregroundStyle(Palette.label)
                    .accessibilityHint(L("Renames the slot."))
                    .listRowBackground(Palette.surface)
            }
            Button(L("Add a slot")) { startNaming(nil) }
                .listRowBackground(Palette.surface)
        } header: {
            Text(L("Slots"))
        } footer: {
            Text(String(localized: "\(model.anytime?.name ?? L("Anytime")) is always last and can’t be removed.", bundle: .module))
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker(L("Appearance"), selection: $appearance) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            .listRowBackground(Palette.surface)
        } footer: {
            Text(L("System follows your device’s light or dark setting."))
        }
    }

    private var day: some View {
        Section {
            Picker(L("Day starts at"), selection: dayStart) {
                ForEach(model.dayStartChoices, id: \.self) { minutes in
                    Text(SettingsCopy.time(minutes)).tag(minutes)
                }
            }
            .listRowBackground(Palette.surface)
        } footer: {
            Text(L("Anything done before then counts toward the day before."))
        }
    }

    private var dayStart: Binding<Int> {
        Binding(
            get: { model.dayStartMinutes ?? Profile.defaultDayStartMinutes },
            set: { minutes in Task { await model.setDayStart(minutes) } }
        )
    }

    private var about: some View {
        Section {
            LabeledContent(L("Version"), value: SettingsCopy.version(model.appVersion))
                .listRowBackground(Palette.surface)
        }
    }
}
