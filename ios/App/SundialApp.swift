import Data
import Features
import SwiftUI

/// The composition root (architecture §3): builds the concrete Data types and injects them into Features.
@main
struct SundialApp: App {
    /// The local database lives as long as the app. P1 never connects it (ADR-014).
    private let store: LocalStore
    @State private var today: TodayModel
    @State private var tasks: TasksModel
    @State private var settings: SettingsModel

    init() {
        let config = AppConfig.current
        let store = LocalStore(.appContainer, backendEnvironment: config.backendEnvironment.rawValue)
        self.store = store
        _today = State(initialValue: TodayModel(home: store.home, tasks: store.tasks, actions: store.tasks, dates: store.dayBoundary))
        _tasks = State(initialValue: TasksModel(home: store.home, tasks: store.tasks, actions: store.tasks, dates: store.dayBoundary))
        _settings = State(initialValue: SettingsModel(home: store.home, profiles: store.home, appVersion: Self.appVersion))
    }

    /// The version and build from Info.plist (project.yml's MARKETING_VERSION and CURRENT_PROJECT_VERSION).
    private static var appVersion: SettingsModel.AppVersion {
        let info = Bundle.main.infoDictionary ?? [:]
        return SettingsModel.AppVersion(
            version: info["CFBundleShortVersionString"] as? String ?? "?",
            build: info["CFBundleVersion"] as? String ?? "?"
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView(today: today, tasks: tasks, settings: settings)
                #if DEBUG
                .task {
                    if DebugSeed.isRequested { await DebugSeed.run(store) }
                }
                #endif
        }
    }
}
