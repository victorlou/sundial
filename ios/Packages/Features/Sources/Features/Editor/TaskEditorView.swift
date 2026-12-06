import Domain
import SwiftUI

/// The task editor (design §5): one form in a sheet, for a new task or an edit that applies from today.
public struct TaskEditorView: View {
    @Bindable private var model: TaskEditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsArchive = false
    /// The title's error shows once the title has been typed in, not on an empty new form.
    @State private var titleTouched = false

    public init(model: TaskEditorModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let form = Binding($model.form), let today = model.today {
                    content(form, today: today)
                } else if let message = model.errorMessage {
                    Text(message)
                        .foregroundStyle(Palette.secondaryLabel)
                        .padding()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
            .navigationTitle(model.isNew ? L("New task") : L("Edit task"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        Task { if await model.save() { dismiss() } }
                    }
                    .disabled(!model.canSave)
                }
            }
        }
        .tint(Palette.accent)
        .interactiveDismissDisabled(model.hasChanges)
        .task { await model.load() }
    }

    private func content(_ form: Binding<TaskForm>, today: LogicalDate) -> some View {
        let errors = model.errors
        return Form {
            if let message = model.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryLabel)
                    .listRowBackground(Color.clear)
            }
            kindSection(form, today: today)
            Section {
                TextField(L("Title"), text: form.title)
                    .onChange(of: form.wrappedValue.title) { titleTouched = true }
                NavigationLink {
                    IconPicker(selection: form.icon)
                } label: {
                    LabeledContent(L("Icon")) {
                        if let icon = form.wrappedValue.icon {
                            Image(systemName: icon)
                                .foregroundStyle(Palette.label)
                                .accessibilityLabel(icon.replacingOccurrences(of: ".", with: " "))
                        } else {
                            Text(L("None"))
                        }
                    }
                }
                TextField(L("Notes"), text: form.notes, axis: .vertical)
                    .lineLimit(1...5)
            } footer: {
                if titleTouched { fieldError(errors[.title]) }
            }
            .listRowBackground(Palette.surface)
            repeatSection(form, today: today, error: errors[.repeats])
            slotsSection(form, error: errors[.slots])
            Section {
                Picker(L("If missed"), selection: Binding(get: { form.wrappedValue.missPolicy }, set: { form.wrappedValue.setMissPolicy($0) })) {
                    ForEach([MissPolicy.vanish, .markMissed, .carryOver], id: \.self) { policy in
                        Text(EditorCopy.name(policy)).tag(policy)
                    }
                }
                .disabled(form.wrappedValue.isFloating)
            } footer: {
                if form.wrappedValue.isFloating {
                    Text(L("Every so often tasks always carry over: the next time counts from when you do it."))
                }
            }
            .listRowBackground(Palette.surface)
            if !model.isNew {
                Section {
                    Button(L("Archive")) { confirmsArchive = true }
                } footer: {
                    Text(L("Changes apply from today. Past days stay as they were."))
                }
                .listRowBackground(Palette.surface)
                .confirmationDialog(
                    String(localized: "Archive \(form.wrappedValue.trimmedTitle)?", bundle: .module),
                    isPresented: $confirmsArchive,
                    titleVisibility: .visible
                ) {
                    Button(L("Archive")) {
                        Task { if await model.archive() { dismiss() } }
                    }
                } message: {
                    Text(L("It leaves Today. Its history is kept."))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .foregroundStyle(Palette.label)
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    // MARK: Kind

    private func kindSection(_ form: Binding<TaskForm>, today: LogicalDate) -> some View {
        let kind = form.wrappedValue.kind
        let options: [Preset?] = Preset.allCases.map { $0 } + (kind == nil ? [nil] : [])
        return Section(L("Kind")) {
            Picker(L("Kind"), selection: Binding<Preset?>(
                get: { form.wrappedValue.kind },
                set: { preset in
                    guard let preset else { return }
                    form.wrappedValue.apply(preset, today: today, slotOrder: model.slotOrder)
                }
            )) {
                ForEach(options, id: \.self) { preset in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(EditorCopy.name(preset))
                            .foregroundStyle(Palette.label)
                        Text(EditorCopy.explanation(preset))
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                    .tag(preset)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .listRowBackground(Palette.surface)
    }

    // MARK: Repeat

    @ViewBuilder
    private func repeatSection(_ form: Binding<TaskForm>, today: LogicalDate, error: String?) -> some View {
        let value = form.wrappedValue
        Section {
            if value.isOnce {
                Toggle(L("Due date"), isOn: Binding(
                    get: { form.wrappedValue.dueDate != nil },
                    set: { form.wrappedValue.dueDate = $0 ? today : nil }
                ))
                if let due = value.dueDate {
                    DatePicker(
                        L("Due"),
                        selection: Binding(get: { due.pickerDate }, set: { form.wrappedValue.dueDate = LogicalDate(pickerDate: $0) }),
                        in: min(due, today).pickerDate...,
                        displayedComponents: .date
                    )
                }
            } else {
                Picker(L("Repeat"), selection: form.unit) {
                    ForEach(TaskForm.Unit.allCases, id: \.self) { Text(EditorCopy.name($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                Stepper(EditorCopy.every(value.every, value.unit), value: form.every, in: 1...99)
                if !value.isFloating {
                    switch value.unit {
                    case .day: EmptyView()
                    case .week: WeekdayRow(selection: form.weekdays)
                    case .month: monthDay(form)
                    }
                    if value.every > 1 {
                        DatePicker(
                            L("Starts"),
                            selection: Binding(get: { value.start.pickerDate }, set: { form.wrappedValue.start = LogicalDate(pickerDate: $0) }),
                            displayedComponents: .date
                        )
                    }
                }
                if value.isFloating, value.asksLastDone {
                    let shown = value.shownLastDone(today: today)
                    DatePicker(
                        L("When did you last do it?"),
                        selection: Binding(get: { shown.pickerDate }, set: { form.wrappedValue.lastDone = LogicalDate(pickerDate: $0) }),
                        in: ...max(shown, today).pickerDate,
                        displayedComponents: .date
                    )
                }
            }
        } header: {
            Text(L("Repeat"))
        } footer: {
            if let error {
                fieldError(error)
            } else if value.isOnce {
                Text(L("Without a date, it’s on Today until it’s done."))
            } else if value.every > 1, !value.isFloating {
                Text(L("Starts sets which days it lands on."))
            }
        }
        .listRowBackground(Palette.surface)
    }

    @ViewBuilder
    private func monthDay(_ form: Binding<TaskForm>) -> some View {
        Picker(L("On"), selection: form.monthMode) {
            Text(L("Day of the month")).tag(TaskForm.MonthMode.day)
            Text(L("Weekday")).tag(TaskForm.MonthMode.weekday)
        }
        .pickerStyle(.segmented)
        switch form.wrappedValue.monthMode {
        case .day:
            Picker(L("Day"), selection: form.monthDay) {
                ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
            }
        case .weekday:
            Picker(L("Which"), selection: form.ordinal) {
                ForEach(EditorCopy.ordinals, id: \.self) { Text(EditorCopy.name($0)).tag($0) }
            }
            Picker(L("Weekday"), selection: form.ordinalWeekday) {
                ForEach(Weekday.allCases, id: \.self) { Text(EditorCopy.name($0)).tag($0) }
            }
        }
    }

    // MARK: Slots

    private func slotsSection(_ form: Binding<TaskForm>, error: String?) -> some View {
        Section {
            ForEach(model.slots, id: \.id) { slot in
                let isOn = form.wrappedValue.slotIds.contains(slot.id)
                Button {
                    form.wrappedValue.toggle(slot.id)
                } label: {
                    HStack {
                        Text(slot.name)
                            .foregroundStyle(Palette.label)
                        Spacer()
                        if isOn {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Palette.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        } header: {
            Text(L("Slots"))
        } footer: {
            if let error {
                fieldError(error)
            } else if form.wrappedValue.isFloating {
                Text(L("Every so often tasks have one slot, so they have one place on Today."))
            }
        }
        .listRowBackground(Palette.surface)
    }

    @ViewBuilder
    private func fieldError(_ error: String?) -> some View {
        if let error {
            Text(error)
                .foregroundStyle(Palette.secondaryLabel)
        }
    }
}

/// Sunday to Saturday (DM-23), each a toggle.
private struct WeekdayRow: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Weekday.allCases, id: \.self) { day in
                let isOn = selection.contains(day)
                Button {
                    if isOn { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(EditorCopy.initial(day))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(isOn ? Palette.onAccent : Palette.label)
                        .background(isOn ? Palette.accent : Palette.background, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(EditorCopy.name(day))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.vertical, 2)
    }
}
