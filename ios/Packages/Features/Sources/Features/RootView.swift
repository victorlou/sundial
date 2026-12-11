import SwiftUI

/// The app's tabs (design §4): Today, Tasks, and Settings.
public struct RootView: View {
    private let today: TodayModel
    private let tasks: TasksModel
    private let settings: SettingsModel

    public init(today: TodayModel, tasks: TasksModel, settings: SettingsModel) {
        self.today = today
        self.tasks = tasks
        self.settings = settings
    }

    public var body: some View {
        TabView {
            Tab(L("Today"), systemImage: "sun.max") {
                TodayView(model: today)
            }
            Tab(L("Tasks"), systemImage: "checklist") {
                TasksView(model: tasks)
            }
            Tab(L("Settings"), systemImage: "gearshape") {
                SettingsView(model: settings)
            }
        }
        .tint(Palette.accent)
    }
}
