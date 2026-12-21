import SwiftData
import SwiftUI

@main
struct HabitiApp: App {
    private let container: ModelContainer
    @State private var settings: AppSettings
    @State private var store: HabitStore
    @State private var shell = ShellState()

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        // UI tests start from a clean slate, in memory, so they never touch real data.
        let testing = arguments.contains("-uiTesting")
        let defaults: UserDefaults
        if testing, let suite = UserDefaults(suiteName: "habiti.uitests") {
            suite.removePersistentDomain(forName: "habiti.uitests")
            defaults = suite
        } else {
            defaults = .standard
        }
        let container = Persistence.makeContainer(inMemory: testing)
        let settings = AppSettings(defaults: defaults)
        let store = HabitStore(context: container.mainContext, settings: settings)
        if arguments.contains("-demoData") {
            store.loadDemoData()
        }
        self.container = container
        _settings = State(initialValue: settings)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(store)
                .environment(shell)
        }
        .modelContainer(container)
    }
}
