import AppIntents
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
    let appearance: Appearance
    let shell = ShellState()
    let reminders = ReminderScheduler()
    let widgets: WidgetWriter

    static let refreshTaskID = "io.github.lukeavr.habiti.refresh"
    private static let milestoneBaseline = "milestones.baselineDone.hundreds"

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
        if testing {
            let folder = URL.temporaryDirectory.appending(path: "UITestBackground", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            // iOS shows a notice when the icon follows the sample wallpaper, which would be in the way.
            appearance = Appearance(defaults: defaults, directory: folder, changesIcon: !arguments.contains("-sampleWallpaper") && !arguments.contains("-darkWallpaper"))
        } else {
            appearance = Appearance(defaults: defaults)
        }
        settings = AppSettings(defaults: defaults)
        store = HabitStore(context: container.mainContext, settings: settings)
        widgets = WidgetWriter(store: store, appearance: appearance)
        if arguments.contains("-demoData") {
            store.loadDemoData()
        }
        if arguments.contains("-milestoneHabit") {
            store.loadMilestoneTestHabit()
        }
        if arguments.contains("-notDueHabit") {
            store.loadNotDueTestHabit()
        }
        if arguments.contains("-longHistory") {
            store.loadLongHistory()
        }
        #if DEBUG
        if arguments.contains("-sampleWallpaper") || arguments.contains("-darkWallpaper") {
            let appearance = appearance
            Task { @MainActor in
                appearance.useWallpaper(true)
                try? await appearance.setBackground(arguments.contains("-darkWallpaper") ? SampleWallpaper.darkData() : SampleWallpaper.data())
                // With the fade that Settings gives it. Without one, a view that is still fading in for the
                // wallpaper can keep the colour from before.
                withAnimation(.easeInOut(duration: 0.3)) { appearance.chooseMatchBackground() }
                if arguments.contains("-missedWallpaper") {
                    appearance.pretendDailyUpdate(since: Date(timeIntervalSinceNow: -4 * 24 * 60 * 60))
                }
            }
        }
        #endif
        reminders.attach(store: store, settings: settings, shell: shell)
        #if DEBUG
        if arguments.contains("-testReminder") {
            NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [reminders] _ in
                MainActor.assumeIsolated { reminders.sendTestReminder() }
            }
        }
        #endif
        store.onChange = { [reminders, widgets] in
            reminders.refresh()
            widgets.refresh()
        }
        store.onSignals = { [reminders] in reminders.send($0) }
        // WID-02: iOS may start Habiti in the background for a tap in the Today widget.
        WidgetTaps.handler = { [unowned self] habit, day, slot in
            store.tapFromWidget(habitID: habit, day: day, slot: slot)
            await finishBackgroundWork()
        }

        // Streaks from before milestones were tracked (M1 data) are recorded without a
        // celebration, so the first M2 launch doesn't celebrate old milestones. The same happens once
        // for the milestones added later, every 100 days (MIL-07).
        if !defaults.bool(forKey: Self.milestoneBaseline) {
            store.checkMilestones(silently: true)
            defaults.set(true, forKey: Self.milestoneBaseline)
        }
    }

    /// Whether this open starts with the welcome: not on the very first launch, which shows onboarding,
    /// and not when a notification or a link opened the app (LCH-02).
    var showsWelcome: Bool {
        (settings.onboardingDone || !store.allHabits().isEmpty) && !shell.openedFromNotification
    }

    /// Deletes every habit, setting and background image on this device, and goes back to onboarding
    /// (SET-01, FD9).
    func deleteAllData() {
        // Close open pages first, so none of them shows a habit that is about to go.
        shell.reset()
        store.deleteAllHabits()
        appearance.reset()
        settings.reset()
        reminders.registerCategories()
        reminders.refresh()
        widgets.refresh()
    }

    /// Brings reminders and widgets up to date now rather than soon, because iOS may pause Habiti as soon as
    /// the work it was started for ends.
    func finishBackgroundWork() async {
        await reminders.reschedule()
        await widgets.update()
    }

    /// iOS's background refresh: schedule the next one, and top up reminders and widgets.
    static func backgroundRefresh() async {
        scheduleRefresh()
        await shared.finishBackgroundWork()
    }

    /// Asks iOS to run the background refresh, which tops up reminders (NTF-02).
    static func scheduleRefresh() {
        Task {
            let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
            request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 60 * 60)
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        }
    }
}

/// Tells the app how it was opened before anything is drawn, so that the welcome doesn't flash up when a
/// notification or a widget opens it (LCH-02).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if options.notificationResponse != nil || !options.urlContexts.isEmpty {
            AppEnvironment.shared.shell.openedFromNotification = true
        }
        return UISceneConfiguration(name: nil, sessionRole: session.role)
    }
}

@main
struct HabitiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let environment = AppEnvironment.shared
    @Environment(\.scenePhase) private var scenePhase

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-widgetGallery") {
            WidgetGallery(writer: environment.widgets)
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(environment.settings)
                .environment(environment.store)
                .environment(environment.shell)
                .environment(environment.reminders)
                .environment(environment.appearance)
                .onOpenURL { environment.shell.open($0, store: environment.store) }
        }
        .modelContainer(environment.container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                environment.appearance.applyMode()
                // Top up reminders whenever the app opens (NTF-02), move ended habits to Archived
                // (FP3), and celebrate milestones reached outside the app (MIL-05).
                environment.store.archiveEndedHabits()
                environment.store.checkMilestones()
                environment.reminders.refresh()
                environment.widgets.refresh()
                // Siri learns the names of the habits (SC-01).
                HabitiShortcuts.updateAppShortcutParameters()
            case .inactive:
                // On the way out of the app: a new accent colour, day start or first day of the week shows
                // in the widgets too.
                environment.widgets.refresh()
            case .background:
                AppEnvironment.scheduleRefresh()
                // NAV-03: Settings remembers its sub-page while the app is open, and starts on its
                // list again at the next app open.
                environment.shell.closeSettingsPages()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(AppEnvironment.refreshTaskID)) {
            await AppEnvironment.backgroundRefresh()
        }
    }
}
