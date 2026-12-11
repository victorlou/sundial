import Domain
import SwiftUI

/// A task's detail (design §6): the title, the stat, the last 16 weeks with backfill, and Recent.
struct TaskDetailView: View {
    @State private var model: TaskDetailModel
    @State private var editor: TaskEditorModel?

    init(model: TaskDetailModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        List {
            if let message = model.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryLabel)
                    .listRowBackground(Color.clear)
                    .onTapGesture { model.dismissError() }
            }
            if model.isMissing {
                Text(L("This task can’t be found."))
                    .foregroundStyle(Palette.secondaryLabel)
                    .listRowBackground(Color.clear)
            } else if let today = model.today, model.record != nil {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                    .listRowSeparator(.hidden)
                Section {
                    HistoryGrid(
                        weeks: model.weeks,
                        slotName: model.slotName,
                        onBackfill: { target, kind in Task { await model.backfill(target, kind) } },
                        onUndo: { target in Task { await model.undo(target) } }
                    )
                    .padding(.vertical, 6)
                    .listRowBackground(Palette.surface)
                } header: {
                    Text(L("Last 16 weeks"))
                }
                recent(today: today)
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .toolbar {
            if !model.isMissing {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("Edit")) { editor = model.editor() }
                }
            }
        }
        .sheet(item: $editor) { TaskEditorView(model: $0) }
        .tint(Palette.accent)
        .task { await model.start() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.title)
                .displayFont(size: 30, relativeTo: .title)
                .foregroundStyle(Palette.label)
                .accessibilityAddTraits(.isHeader)
            if let schedule = model.schedule {
                Text(schedule)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryLabel)
            }
            if let stat = model.stat {
                Text(TasksCopy.stat(stat))
                    .font(.headline)
                    .foregroundStyle(Palette.label)
            }
            if model.isArchived {
                Text(L("Archived"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func recent(today: LogicalDate) -> some View {
        Section {
            if model.recent.isEmpty {
                Text(L("Nothing done yet."))
                    .foregroundStyle(Palette.secondaryLabel)
            }
            ForEach(model.recent, id: \.id) { action in
                let slot = model.namesSlots ? model.slotName(action.slotId) : nil
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TasksCopy.recentTitle(action))
                            .foregroundStyle(action.isRevoked ? Palette.secondaryLabel : Palette.label)
                            .strikethrough(action.isRevoked)
                        Text(TasksCopy.recentDetail(action, slotName: slot))
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                    Spacer()
                    if action.isRevoked {
                        Text(L("Undone"))
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(TasksCopy.recentLabel(action, slotName: slot))
            }
            .listRowBackground(Palette.surface)
        } header: {
            Text(L("Recent"))
        }
    }
}
