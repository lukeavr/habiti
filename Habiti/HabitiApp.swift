import BackgroundTasks
import SwiftData
import SwiftUI

/// The objects the whole app shares. Created once, before the first scene, so a reminder's Done
/// button can log a habit even when iOS starts Habiti in the background for it (spec 5.2).
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let container: ModelContainer
    let settings: AppSettings
    let store: HabitStore
    let shell = ShellState()
    let reminders = ReminderScheduler()

    static let refreshTaskID = "io.github.lukeavr.habiti.refresh"
    private static let milestoneBaseline = "milestones.baselineDone"

    private init() {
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
        container = Persistence.makeContainer(inMemory: testing)
        settings = AppSettings(defaults: defaults)
        store = HabitStore(context: container.mainContext, settings: settings)
        if arguments.contains("-demoData") {
            store.loadDemoData()
        }
        if arguments.contains("-milestoneHabit") {
            store.loadMilestoneTestHabit()
        }
        reminders.attach(store: store, settings: settings, shell: shell)
        store.onChange = { [reminders] in reminders.refresh() }

        // Streaks from before milestones were tracked (M1 data) are recorded without a
        // celebration, so the first M2 launch doesn't celebrate old milestones.
        if !defaults.bool(forKey: Self.milestoneBaseline) {
            store.checkMilestones(silently: true)
            defaults.set(true, forKey: Self.milestoneBaseline)
        }
    }

    /// iOS's background refresh: schedule the next one and top up reminders.
    static func backgroundRefresh() async {
        scheduleRefresh()
        await shared.reminders.reschedule()
    }

    /// Asks iOS to run the background refresh, which tops up reminders (NTF-02).
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

@main
struct HabitiApp: App {
    private let environment = AppEnvironment.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment.settings)
                .environment(environment.store)
                .environment(environment.shell)
                .environment(environment.reminders)
        }
        .modelContainer(environment.container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Top up reminders whenever the app opens (NTF-02), move ended habits to Archived
                // (FP3), and celebrate milestones reached outside the app (MIL-05).
                environment.store.archiveEndedHabits()
                environment.store.checkMilestones()
                environment.reminders.refresh()
            case .background:
                AppEnvironment.scheduleRefresh()
                // NAV-03: Settings remembers its sub-page while the app is open, and starts on its
                // list again at the next app open.
                environment.shell.settingsPath = NavigationPath()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(AppEnvironment.refreshTaskID)) {
            await AppEnvironment.backgroundRefresh()
        }
    }
}
