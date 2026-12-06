import Domain
import Observation
import SwiftUI

/// P1 placeholder until Today (build step 3): sets up the household of one and lists its slots, read back from
/// the local database, so a run shows the whole round trip.
@MainActor @Observable
public final class PlaceholderModel {
    public private(set) var slotNames: [String] = []
    public private(set) var failure: String?

    private let home: any HomeRepository

    public init(home: any HomeRepository) {
        self.home = home
    }

    /// Runs for as long as the view is on screen.
    public func start() async {
        do {
            let household = try await home.bootstrap().household
            for try await slots in home.observeSlots(household: household.id) {
                slotNames = slots.filter { !$0.isArchived }.map(\.name)
            }
        } catch {
            failure = String(describing: error)
        }
    }
}

/// Shows which variant and backend this build is, and the slots from the local database.
public struct PlaceholderView: View {
    private let appName: String
    private let backendEnvironment: String
    private let model: PlaceholderModel

    public init(appName: String, backendEnvironment: String, model: PlaceholderModel) {
        self.appName = appName
        self.backendEnvironment = backendEnvironment
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 8) {
            Text(appName)
                .font(.largeTitle.bold())
            Text("Backend: \(backendEnvironment)")
                .foregroundStyle(.secondary)
            if let failure = model.failure {
                Text(failure)
                    .foregroundStyle(.red)
            } else {
                Text(model.slotNames.joined(separator: " · "))
                    .accessibilityIdentifier("slots")
            }
        }
        .padding()
        .task { await model.start() }
    }
}
