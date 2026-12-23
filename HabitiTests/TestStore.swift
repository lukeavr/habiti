import Foundation
import SwiftData
@testable import Habiti

/// Makes an empty store in memory for a test, with settings of its own.
@MainActor
enum TestStore {
    /// A context doesn't keep its container alive, so the containers are kept until the tests end.
    private static var containers: [ModelContainer] = []

    static func make() throws -> HabitStore {
        let configuration = ModelConfiguration(UUID().uuidString, schema: Schema(versionedSchema: HabitiSchemaV4.self), isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try Persistence.open(configuration)
        containers.append(container)
        let suite = "habiti.tests.\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let store = HabitStore(context: container.mainContext, settings: settings)
        store.feedback = SilentFeedback()
        return store
    }

    static func appearance() -> Appearance {
        Appearance(
            defaults: UserDefaults(suiteName: "habiti.tests.\(UUID().uuidString)")!,
            directory: .temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory),
            changesIcon: false
        )
    }
}

/// Plays nothing.
@MainActor
private final class SilentFeedback: FeedbackPlaying {
    func play(_ kind: FeedbackKind, settings: AppSettings) {}
}
