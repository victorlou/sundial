import Domain
import SwiftUI

/// Today (design §4): the header, the slot sections, and the snoozed footer.
public struct TodayView: View {
    private let model: TodayModel
    @State private var customSnooze: TodayItem?
    @State private var showsSnoozed = false
    @State private var editor: TaskEditorModel?
    @State private var path: [TaskID] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: TodayModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack(path: $path) {
            list
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L("Add a task"), systemImage: "plus") { editor = model.editor(.new) }
                    }
                }
                .navigationDestination(for: TaskID.self) { id in
                    TaskDetailView(model: model.detail(id))
                }
        }
        .tint(Palette.accent)
        .sheet(item: $editor) { TaskEditorView(model: $0) }
        .task { await model.start() }
    }

    private var list: some View {
        List {
            if let date = model.date {
                TodayHeader(date: date, resolved: model.progress.resolved, total: model.progress.total)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
                    .listRowSeparator(.hidden)
            }
            if let message = model.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryLabel)
                    .listRowBackground(Color.clear)
                    .onTapGesture { model.dismissError() }
            }
            if let empty = emptyMessage {
                VStack(alignment: .leading, spacing: 12) {
                    Text(empty)
                        .font(.body)
                        .foregroundStyle(Palette.secondaryLabel)
                    if model.content == .noTasks {
                        Button(L("Add a task")) { editor = model.editor(.new) }
                            .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if let date = model.date {
                ForEach(model.sections, id: \.slot?.id) { section in
                    slotSection(section, today: date)
                }
                snoozedFooter(today: date)
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: model.sections)
        .sensoryFeedback(trigger: model.feedback) { _, new in
            switch new?.kind {
            case .success: .success
            case .soft: .impact(weight: .light)
            case .allDone: .impact(weight: .heavy)
            case nil: nil
            }
        }
        .sheet(item: $customSnooze) { item in
            CustomSnoozeSheet(title: item.task.title) { days in
                Task { await model.snooze(item, days: days) }
            }
        }
    }

    private var emptyMessage: String? {
        switch model.content {
        case .loading, .items: model.isAllDone ? L("All done for today.") : nil
        case .noTasks: L("Nothing here yet.")
        case .nothingDue: L("Nothing due today.")
        }
    }

    // MARK: Slots

    private func slotSection(_ section: TodaySection, today: LogicalDate) -> some View {
        let id = section.slot?.id
        let isCollapsed = model.collapsed.contains(id)
        let open = section.items.count { $0.resolution == .open }
        return Section {
            if !isCollapsed {
                ForEach(section.items, id: \.lane) { item in
                    row(item, today: today)
                }
            }
        } header: {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { model.toggleCollapsed(id) }
            } label: {
                HStack(spacing: 6) {
                    Text(section.slot?.name ?? L("Anytime"))
                        .foregroundStyle(Palette.label)
                    Spacer()
                    Text(TodayCopy.left(open))
                        .foregroundStyle(Palette.secondaryLabel)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .foregroundStyle(Palette.secondaryLabel)
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .textCase(nil)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isCollapsed ? L("Collapsed") : L("Expanded"))
            .accessibilityHint(isCollapsed ? L("Shows this slot’s items") : L("Hides this slot’s items until tomorrow"))
        }
    }

    private func row(_ item: TodayItem, today: LogicalDate) -> some View {
        TodayRow(
            item: item,
            today: today,
            canSnooze: model.canSnooze(item),
            onToggle: { Task { await model.toggle(item) } },
            onSkip: { Task { await model.skip(item) } },
            onSnooze: { choice in
                switch choice {
                case .days(let days): Task { await model.snooze(item, days: days) }
                case .custom: customSnooze = item
                }
            },
            onEdit: { editor = model.editor(.edit(item.task.id)) },
            onOpen: { path.append(item.task.id) }
        )
        .listRowBackground(Palette.surface)
    }

    // MARK: Snoozed

    @ViewBuilder
    private func snoozedFooter(today: LogicalDate) -> some View {
        if !model.snoozed.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsSnoozed) {
                    ForEach(model.snoozed, id: \.lane) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.task.title)
                                    .foregroundStyle(Palette.label)
                                if let until = item.snoozedUntil {
                                    Text(TodayCopy.back(until, today: today))
                                        .font(.subheadline)
                                        .foregroundStyle(Palette.secondaryLabel)
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(TodayCopy.accessibilityLabel(for: item, today: today))
                            Spacer()
                            Button(L("Unsnooze")) { Task { await model.unsnooze(item) } }
                                .buttonStyle(.borderless)
                        }
                    }
                } label: {
                    Label(String(localized: "\(model.snoozed.count) snoozed", bundle: .module), systemImage: "zzz")
                        .foregroundStyle(Palette.secondaryLabel)
                        .font(.subheadline)
                }
            }
            .listRowBackground(Color.clear)
        }
    }
}

extension TodayItem: @retroactive Identifiable {
    public var id: Lane { lane }
}
