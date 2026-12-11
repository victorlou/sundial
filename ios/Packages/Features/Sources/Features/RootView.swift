import SwiftUI

/// The app's tabs (design §4): Today and Tasks. Settings joins them in P1 step 6.
public struct RootView: View {
    private let today: TodayModel
    private let tasks: TasksModel

    public init(today: TodayModel, tasks: TasksModel) {
        self.today = today
        self.tasks = tasks
    }

    public var body: some View {
        TabView {
            Tab(L("Today"), systemImage: "sun.max") {
                TodayView(model: today)
            }
            Tab(L("Tasks"), systemImage: "checklist") {
                TasksView(model: tasks)
            }
        }
        .tint(Palette.accent)
    }
}
