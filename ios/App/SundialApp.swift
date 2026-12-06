import Data
import Features
import SwiftUI

/// The composition root (architecture §3): builds the concrete Data types and injects them into Features.
@main
struct SundialApp: App {
    private let config: AppConfig
    /// The local database lives as long as the app. P1 never connects it (ADR-014).
    private let store: LocalStore
    @State private var placeholder: PlaceholderModel

    init() {
        let config = AppConfig.current
        let store = LocalStore(.appContainer, backendEnvironment: config.backendEnvironment.rawValue)
        self.config = config
        self.store = store
        _placeholder = State(initialValue: PlaceholderModel(home: store.home))
    }

    var body: some Scene {
        WindowGroup {
            PlaceholderView(
                appName: config.displayName,
                backendEnvironment: config.backendEnvironment.rawValue,
                model: placeholder
            )
        }
    }
}
