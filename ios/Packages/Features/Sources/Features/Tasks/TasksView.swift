import Domain
import SwiftUI

/// The Tasks tab (design §6): the task list, which is also the way into each task's history.
public struct TasksView: View {
    private let model: TasksModel
    @State private var editor: TaskEditorModel?
    @State private var showsArchived = false

    public init(model: TasksModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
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
            // Newsreader, like Today's weekday (design §2), so it's a row rather than the navigation title.
            Text(L("Tasks"))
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
            if model.content == .noTasks {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("Nothing here yet."))
                        .foregroundStyle(Palette.secondaryLabel)
                    Button(L("Add a task")) { editor = model.editor(.new) }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if !model.active.isEmpty {
                Section {
                    ForEach(model.active) { row($0) }
                }
            }
            if !model.archived.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsArchived) {
                        ForEach(model.archived) { row($0) }
                    } label: {
                        Text(String(localized: "Archived (\(model.archived.count))", bundle: .module))
                            .foregroundStyle(Palette.secondaryLabel)
                            .font(.subheadline)
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }

    private func row(_ row: TasksModel.Row) -> some View {
        NavigationLink(value: row.id) {
            HStack(spacing: 12) {
                if let icon = row.task.icon {
                    Image(systemName: icon)
                        .foregroundStyle(Palette.secondaryLabel)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.task.title)
                        .foregroundStyle(row.task.isArchived ? Palette.secondaryLabel : Palette.label)
                    if let schedule = row.schedule {
                        Text(schedule)
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                    if let stat = row.stat {
                        Text(TasksCopy.stat(stat))
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(Palette.surface)
    }
}
