import HabitiCore
import SwiftData
import SwiftUI
import UIKit

/// The three main screens, with Habits in the middle (spec 4.3), plus the + button.
enum AppTab: Hashable {
    case statistics, habits, settings
    /// The + button. It is never selected: tapping it opens the add habit sheet.
    case add

    /// The screens in order, left to right, for swiping (NAV-02).
    static let screens: [AppTab] = [.statistics, .habits, .settings]
}

/// What the add and edit sheet is showing.
enum EditorTarget: Identifiable {
    case new(HabitDraft)
    case edit(Habit)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let habit): return habit.id.uuidString
        }
    }
}

/// State shared by the shell and the screens inside it.
@MainActor
@Observable
final class ShellState {
    var selection: AppTab = .habits
    var editor: EditorTarget?
    /// Goes up by one when Habits should scroll back to now (NAV-01, DV-07).
    var scrollToNowToken = 0
    /// The Settings navigation path. It is kept while the user visits other screens, so coming
    /// back to Settings shows the same sub-page, and cleared each time the app goes to the
    /// background, so every app open starts on the Settings list (NAV-03).
    var settingsPath = NavigationPath()
    /// The day Day view is showing just below its top bar, named by the header above the picker
    /// (DV-01). Nil until Day view reports one, which means today.
    var dayInView: LocalDay?
    /// Set when the app was opened from a notification, so the greeting doesn't show (LCH-02).
    var openedFromNotification = false
    /// A log screen to open, from a reminder's Log… button (spec 5.2).
    var pendingLog: PendingLog?
    @ObservationIgnored let swipeArbiter = SwipeArbiter()
}

/// The navigation shell (spec 2.2 and 4.3).
///
/// - The three main screens sit side by side in a pager, like Home Screen pages, underneath the
///   native Liquid Glass tab bar. A swipe moves the screens with the finger and settles on the
///   nearest one with a spring; letting go before a quarter of the width, without a flick, springs
///   back. Tapping a tab slides the new screen in from its side in about 0.35 seconds, and the
///   glass disc moves in step. There is a gentle rubber band at both ends and no wrap-around.
///   With Reduce Motion on, taps and swipes cross-fade instead (FD11, M2-13 to M2-15).
/// - The standard TabView draws only the tab bar, with the moving glass disc, at the bottom of the
///   screen. Its pages are empty and clear, so the pager shows through the glass.
/// - The + button is a tab with the iOS 27 prominent role, which iOS draws as a separate glass
///   circle beside the tab bar. It appears on Habits only, so on Statistics and Settings the tab
///   bar stretches across the freed space with the system's glass morph (NAV-06). Tapping it
///   opens the add sheet instead of switching screens.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Namespace private var namespace

    @State private var showOnboarding = false
    @State private var greeting: String?
    @State private var didLaunch = false
    /// The pager's position: 0 for Statistics, 1 for Habits, 2 for Settings.
    @State private var position: CGFloat = 1
    /// How far the finger has moved the pager, in points.
    @State private var dragOffset: CGFloat = 0
    @State private var logTarget: LogTarget?

    /// The height of the tab bar area at the bottom, above the home indicator.
    private static let tabAreaHeight: CGFloat = 96
    /// How much room the screens leave at the bottom for the tab bar.
    private static let barInset: CGFloat = 72

    var body: some View {
        @Bindable var shell = shell
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .bottom) {
                pager(width: width)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear.frame(height: Self.barInset)
                    }
                    .gesture(screenSwipe(width: width))
                tabBar
                    .frame(height: Self.tabAreaHeight + geometry.safeAreaInsets.bottom)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // Where the + button sits, so the add sheet can expand out of it (spec 2.2).
            Color.clear
                .frame(width: 56, height: 56)
                .matchedTransitionSource(id: "add", in: namespace)
                .padding(.trailing, 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(item: $shell.editor) { target in
            HabitEditorSheet(target: target, today: store.today)
                .navigationTransition(.zoom(sourceID: "add", in: namespace))
        }
        .sheet(item: $logTarget) { target in
            LogSheet(target: target)
        }
        .overlay(alignment: .top) {
            if let greeting {
                GreetingCapsule(text: greeting)
                    .padding(.top, 60)
                    .transition(.opacity)
                    .onTapGesture { dismissGreeting() }
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                showOnboarding = false
            }
        }
        .fullScreenCover(item: celebration) { celebration in
            MilestoneCelebrationView(celebration: celebration) {
                if !store.celebrations.isEmpty { store.celebrations.removeFirst() }
            }
        }
        .onChange(of: shell.selection) { _, selection in
            guard let index = AppTab.screens.firstIndex(of: selection), CGFloat(index) != position else { return }
            withAnimation(Self.slide(reduceMotion: reduceMotion)) {
                position = CGFloat(index)
                dragOffset = 0
            }
        }
        .onChange(of: shell.pendingLog) { _, pending in
            openPendingLog(pending)
        }
        .onAppear(perform: launch)
    }

    // MARK: Pager

    private static func slide(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.35, bounce: 0.12)
    }

    @ViewBuilder
    private func pager(width: CGFloat) -> some View {
        let current = AppTab.screens.firstIndex(of: shell.selection) ?? 1
        if reduceMotion {
            // M2-15: with Reduce Motion on, screens cross-fade instead of sliding.
            ZStack {
                ForEach(Array(AppTab.screens.enumerated()), id: \.offset) { index, tab in
                    screen(tab)
                        .opacity(index == current ? 1 : 0)
                        .allowsHitTesting(index == current)
                        .accessibilityHidden(index != current)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(Array(AppTab.screens.enumerated()), id: \.offset) { index, tab in
                    screen(tab)
                        .frame(width: width)
                        .allowsHitTesting(index == current)
                        .accessibilityHidden(index != current)
                }
            }
            .frame(width: width, alignment: .leading)
            .offset(x: -position * width + dragOffset)
        }
    }

    @ViewBuilder
    private func screen(_ tab: AppTab) -> some View {
        switch tab {
        case .statistics:
            PlaceholderScreen(
                title: "Statistics",
                systemImage: "chart.bar",
                message: "Your streaks and heat maps arrive in M3."
            )
        case .habits:
            HabitsScreen()
        case .settings:
            SettingsScreen()
        case .add:
            EmptyView()
        }
    }

    /// The native tab bar on its own. Its pages are empty: the screens
    /// themselves live in the pager behind it.
    private var tabBar: some View {
        TabView(selection: tabSelection) {
            Tab("Statistics", systemImage: "chart.bar.fill", value: AppTab.statistics) {
                clearPage
            }
            Tab("Habits", systemImage: "checkmark.circle.fill", value: AppTab.habits) {
                clearPage
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                clearPage
            }
            if shell.selection == .habits {
                Tab("Add habit", systemImage: "plus", value: AppTab.add, role: .prominent) {
                    clearPage
                }
            }
        }
        .tabBarMinimizeBehavior(.never)
    }

    private var clearPage: some View {
        Color.clear
            .background(ClearTabPageBackground())
            .accessibilityHidden(true)
    }

    /// Tapping + opens the add sheet; tapping the current tab scrolls it back to its start (NAV-01).
    private var tabSelection: Binding<AppTab> {
        Binding {
            shell.selection
        } set: { newValue in
            if newValue == .add {
                shell.editor = .new(HabitDraft(today: store.today))
            } else if newValue == shell.selection {
                if newValue == .habits { shell.scrollToNowToken += 1 }
                if newValue == .settings { shell.settingsPath = NavigationPath() }
            } else {
                // NAV-01: the light selection haptic as the screen slides over.
                store.feedback.play(.selection, settings: settings)
                shell.selection = newValue
            }
        }
    }

    /// Whether the screen swipe is allowed: not while a sheet is open.
    private var swipeEnabled: Bool {
        shell.editor == nil && logTarget == nil
    }

    /// Inside a Settings sub-page, a swipe that starts at the left edge is the standard back swipe,
    /// so the screen swipe leaves that strip alone (NAV-03).
    private var screenSwipeEdgeExclusion: CGFloat {
        shell.selection == .settings && !shell.settingsPath.isEmpty ? 28 : 0
    }

    /// Swipes between the three screens (NAV-02). A swipe must travel at least 25% of the screen
    /// width, or be a quick flick. A swipe that starts on a habit row belongs to the row (NAV-04).
    private func screenSwipe(width: CGFloat) -> HorizontalPan {
        HorizontalPan(
            leadingEdgeExclusion: screenSwipeEdgeExclusion,
            onChanged: { value in
                guard swipeEnabled, !shell.swipeArbiter.rowRecentlySwiped else {
                    dragOffset = 0
                    return
                }
                guard !reduceMotion else { return }
                let index = AppTab.screens.firstIndex(of: shell.selection) ?? 1
                let atEdge = (value.translation > 0 && index == 0) || (value.translation < 0 && index == AppTab.screens.count - 1)
                // The screens follow the finger, with a gentle rubber band at both ends.
                dragOffset = atEdge ? Self.rubberBand(value.translation, width: width) : value.translation
            },
            onEnded: { value in
                guard swipeEnabled, !shell.swipeArbiter.rowRecentlySwiped else {
                    withAnimation(Self.slide(reduceMotion: reduceMotion)) { dragOffset = 0 }
                    return
                }
                let travelled = abs(value.translation) > value.width * 0.25
                let flicked = abs(value.velocity) > 700 && (value.velocity > 0) == (value.translation > 0)
                let index = AppTab.screens.firstIndex(of: shell.selection) ?? 1
                // Swiping right (finger moving right) shows the screen on the left.
                let target = value.translation > 0 ? index - 1 : index + 1
                if (travelled || flicked) && AppTab.screens.indices.contains(target) {
                    store.feedback.play(.selection, settings: settings)
                    withAnimation(Self.slide(reduceMotion: reduceMotion)) {
                        position = CGFloat(target)
                        dragOffset = 0
                    }
                    shell.selection = AppTab.screens[target]
                } else {
                    // Let go early: spring back.
                    withAnimation(Self.slide(reduceMotion: reduceMotion)) { dragOffset = 0 }
                }
            },
            onCancelled: {
                withAnimation(Self.slide(reduceMotion: reduceMotion)) { dragOffset = 0 }
            }
        )
    }

    /// A resistance that grows with distance, like the ends of a Home Screen.
    private static func rubberBand(_ translation: CGFloat, width: CGFloat) -> CGFloat {
        let limit = width * 0.12
        let distance = abs(translation)
        let resisted = limit * (1 - 1 / (distance / limit * 0.55 + 1))
        return translation < 0 ? -resisted : resisted
    }

    // MARK: Celebrations and notifications

    private var celebration: Binding<Celebration?> {
        Binding {
            showOnboarding ? nil : store.celebrations.first
        } set: { value in
            if value == nil, !store.celebrations.isEmpty {
                store.celebrations.removeFirst()
            }
        }
    }

    private func openPendingLog(_ pending: PendingLog?) {
        guard let pending, let habit = store.habit(id: pending.habitID) else { return }
        shell.pendingLog = nil
        shell.editor = nil
        shell.selection = .habits
        logTarget = LogTarget(habit: habit, day: pending.day, slot: pending.slot, focusNote: false)
    }

    private func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        position = CGFloat(AppTab.screens.firstIndex(of: shell.selection) ?? 1)
        // Onboarding shows once, on the first launch on a device with no habits (ONB-01).
        if !settings.onboardingDone && habits.isEmpty {
            showOnboarding = true
            return
        }
        settings.onboardingDone = true
        openPendingLog(shell.pendingLog)
        // LCH-02: no greeting when the app is opened from a notification.
        guard !shell.openedFromNotification else { return }
        // The greeting fades in over the Habits screen for under a second, only on a fresh launch
        // (LCH-01, LCH-02). It never delays using the app.
        withAnimation(.easeOut(duration: 0.2)) {
            greeting = settings.greeting
        }
        Task {
            try? await Task.sleep(for: .milliseconds(850))
            dismissGreeting()
        }
    }

    private func dismissGreeting() {
        withAnimation(.easeIn(duration: 0.15)) {
            greeting = nil
        }
    }
}

/// The launch greeting: a glass capsule (LCH-01).
struct GreetingCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.headline)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .accessibilityIdentifier("greeting")
    }
}

/// A simple empty screen used until each tab is built.
struct PlaceholderScreen: View {
    let title: LocalizedStringKey
    let systemImage: String
    let message: LocalizedStringKey

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
                .navigationTitle(title)
        }
    }
}

enum BuildInfo {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var flavour: String {
        #if SIDELOAD
        return String(localized: "Sideload (data stays on this iPhone)")
        #else
        return String(localized: "Standard")
        #endif
    }
}

/// SwiftUI on iOS has no way to make a tab's page transparent, and UIKit gives each page an opaque
/// system background. This clears the backgrounds between an empty tab page and its tab bar
/// controller, so the pager behind the tab bar shows through the glass, as content scrolls under it.
private struct ClearTabPageBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> ClearingView { ClearingView() }
    func updateUIView(_ uiView: ClearingView, context: Context) {}

    final class ClearingView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clearAncestors()
            // The tab bar controller adds its views over several runs of the main loop.
            DispatchQueue.main.async { [weak self] in self?.clearAncestors() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            clearAncestors()
        }

        private func clearAncestors() {
            var view = superview
            var steps = 0
            while let current = view, steps < 16 {
                current.backgroundColor = .clear
                // Stop at the tab bar controller's own view, so nothing outside the tab view changes.
                if current.next is UITabBarController { break }
                view = current.superview
                steps += 1
            }
        }
    }
}
