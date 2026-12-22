import HabitiCore
import SwiftData
import SwiftUI
import UIKit

/// The three main screens, with Habits in the middle (spec 4.3), plus the + button.
enum AppTab: Hashable {
    case statistics, habits, settings

    /// The screens in order, left to right, for swiping (NAV-02).
    static let screens: [AppTab] = [.statistics, .habits, .settings]
}

/// What the add and edit sheet is showing.
enum EditorTarget: Identifiable {
    case new(HabitDraft)
    case edit(Habit)
    /// A habit that ended, starting again from a new date (FP3).
    case restart(Habit)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let habit), .restart(let habit): return habit.id.uuidString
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
    /// The Habits view shown: Day, Week, Month or Year. Remembered while the app runs, and Day at each
    /// launch (NAV-05, LCH-03).
    var period: HabitsPeriod = .day
    /// Habit detail pushed on Habits or on Statistics.
    var habitsPath: [HabitRoute] = []
    var statisticsPath: [HabitRoute] = []
    /// A day for Day view to scroll to, after a tap in Week, Month, Year or Habit detail (M3-02).
    var dayRequest: LocalDay?
    /// True while the Statistics cards are being edited, when a sideways drag belongs to the list.
    var editingStatistics = false
    @ObservationIgnored let swipeArbiter = SwipeArbiter()

    /// Opens a day in Day view (WK-02, MN-02, YR-01, HD-05).
    func openDay(_ day: LocalDay) {
        dayRequest = day
        habitsPath = []
        period = .day
        selection = .habits
    }

    /// Whether Habit detail is open on the current screen. The back swipe goes back there, and the
    /// screen swipe is off (NAV-03).
    var showsDetail: Bool {
        switch selection {
        case .habits: return !habitsPath.isEmpty
        case .statistics: return !statisticsPath.isEmpty
        case .settings: return false
        }
    }

    /// Back to how the app starts, for Delete all data (SET-01).
    func reset() {
        settingsPath = NavigationPath()
        habitsPath = []
        statisticsPath = []
        period = .day
        dayInView = nil
        dayRequest = nil
        editingStatistics = false
        selection = .habits
    }
}

/// Habit detail for one habit (spec 4.15).
struct HabitRoute: Hashable {
    let habitID: UUID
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
/// - The + button is Habiti's own glass circle beside the tab bar, on Habits only (NAV-06). Going
///   to Habits, the tab bar shifts left over about 0.6 seconds and a small bubble pops out of its
///   right-hand side and grows into the + button. Leaving Habits, the button shrinks back into the
///   bar and the bar shifts back to the centre. It is drawn by Habiti rather than as a tab with the
///   prominent role, because iOS's own change between the two layouts can't be slowed or shaped.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(Appearance.self) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
    static let barInset: CGFloat = 72
    /// The + button's size, the same height as the tab bar.
    private static let addSize: CGFloat = 62
    /// The space between the tab bar and the + button.
    private static let addGap: CGFloat = 8
    /// The width of the three-tab bar on iPhone, measured from the simulator screenshots. The bar
    /// sizes itself to its tabs and sits in the middle of the screen.
    private static let barWidth: CGFloat = 272

    var body: some View {
        @Bindable var shell = shell
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .bottom) {
                pager(width: width)
                    .gesture(screenSwipe(width: width))
                tabBar
                    // NAV-06: on Habits the bar shifts left to make room for the + button, so the
                    // bar and the button sit together in the middle. A slow, gentle spring.
                    .offset(x: barShifted ? -(Self.addSize + Self.addGap) / 2 : 0)
                    .animation(Self.barShift(reduceMotion: reduceMotion), value: barShifted)
                    .frame(height: Self.tabAreaHeight + geometry.safeAreaInsets.bottom)
                    .ignoresSafeArea(edges: .bottom)
            }
            .overlay {
                addButtonLayer(in: geometry)
            }
            .onChange(of: WindowSize(geometry), initial: true) { _, size in
                appearance.windowSize = size.size
            }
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
        .onChange(of: settings.onboardingDone) { _, done in
            // SET-01: after Delete all data, the app is back in its first-launch state.
            if !done { showOnboarding = true }
        }
        .onAppear(perform: launch)
        // Buttons, switches and the selected tab follow the accent colour (spec 2.4), in sheets too.
        .tint(appearance.accent)
    }

    // MARK: + button

    /// Whether the + button shows: on Habits only (NAV-06).
    private var showsAdd: Bool {
        shell.selection == .habits && shell.habitsPath.isEmpty
    }

    /// On iPhone the tab bar is at the bottom and shifts to make room. On iPad it is at the top,
    /// so the + button floats at the bottom right and nothing shifts.
    private var barShifted: Bool {
        showsAdd && horizontalSizeClass == .compact
    }

    private static func barShift(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.6, bounce: 0.15)
    }

    /// The + button, placed beside the tab bar. It pops out of the bar's right-hand side as a small
    /// bubble and grows into the button (NAV-06).
    @ViewBuilder
    private func addButtonLayer(in geometry: GeometryProxy) -> some View {
        let compact = horizontalSizeClass == .compact
        let size = geometry.size
        let bottom = geometry.safeAreaInsets.bottom
        // The tab bar's centre line: it sits 12 points lower than the home indicator area, and is
        // as tall as the button.
        let centreY = size.height + bottom - max(bottom - 12, 8) - Self.addSize / 2
        // With the bar shifted left by half the button and gap, the bar's right edge lands here.
        let barRight = size.width / 2 + Self.barWidth / 2 - (Self.addSize + Self.addGap) / 2
        let centreX = compact
            ? barRight + Self.addGap + Self.addSize / 2
            : size.width - 24 - Self.addSize / 2
        let centre = CGPoint(x: centreX, y: compact ? centreY : size.height - 24 - Self.addSize / 2)
        // The bubble starts at the bar's right-hand edge, and grows about its own centre.
        let popDistance = compact ? Self.addGap + Self.addSize / 2 : 0
        let anchor = UnitPoint(x: centre.x / max(size.width, 1), y: centre.y / max(size.height, 1))
        ZStack {
            if showsAdd {
                AddHabitButton(size: Self.addSize) {
                    shell.editor = .new(HabitDraft(today: store.today))
                }
                .matchedTransitionSource(id: "add", in: namespace)
                .position(centre)
                .transition(reduceMotion ? .opacity : .bubble(from: -popDistance, anchor: anchor))
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(addAnimation, value: showsAdd)
    }

    /// The bubble grows out a moment after the bar starts to move, with a little bounce. Going
    /// away, it shrinks back into the bar quickly, before the bar has finished moving.
    private var addAnimation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.25) }
        return showsAdd
            ? .spring(duration: 0.5, bounce: 0.35).delay(0.15)
            : .easeIn(duration: 0.22)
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
            StatisticsScreen()
        case .habits:
            HabitsScreen()
        case .settings:
            SettingsScreen()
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
        }
        .tabBarMinimizeBehavior(.never)
    }

    private var clearPage: some View {
        Color.clear
            .background(ClearTabPageBackground())
            .accessibilityHidden(true)
    }

    /// Tapping the current tab scrolls it back to its start (NAV-01).
    private var tabSelection: Binding<AppTab> {
        Binding {
            shell.selection
        } set: { newValue in
            if newValue == shell.selection {
                if newValue == .habits {
                    if shell.habitsPath.isEmpty { shell.scrollToNowToken += 1 } else { shell.habitsPath = [] }
                }
                if newValue == .statistics { shell.statisticsPath = [] }
                if newValue == .settings { shell.settingsPath = NavigationPath() }
            } else {
                // NAV-01: the light selection haptic as the screen slides over.
                store.feedback.play(.selection, settings: settings)
                shell.selection = newValue
            }
        }
    }

    /// Whether the screen swipe is allowed: not while a sheet or Habit detail is open.
    private var swipeEnabled: Bool {
        shell.editor == nil && logTarget == nil && !shell.showsDetail && !shell.editingStatistics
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
            onBegan: { value in
                // NAV-04: a swipe to the right that starts on a habit row belongs to the row.
                if swipeEnabled && shell.selection == .habits && shell.period == .day {
                    _ = shell.swipeArbiter.begin(at: value.start, translation: value.translation)
                }
            },
            onChanged: { value in
                if shell.swipeArbiter.isRowSwipe {
                    shell.swipeArbiter.changed(value.translation)
                    return
                }
                guard swipeEnabled else {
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
                if shell.swipeArbiter.isRowSwipe {
                    shell.swipeArbiter.ended(value.translation, velocity: value.velocity)
                    return
                }
                guard swipeEnabled else {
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
                shell.swipeArbiter.cancelled()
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

/// The + button: a glass circle with a plus, beside the tab bar on Habits (NAV-06, spec 2.2).
struct AddHabitButton: View {
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("Add habit"))
        .accessibilityIdentifier("addHabit")
    }
}

extension AnyTransition {
    /// A bubble that pops out of a point to the left of the view, `distance` points away, and grows
    /// into the view (NAV-06).
    static func bubble(from distance: CGFloat, anchor: UnitPoint) -> AnyTransition {
        .modifier(
            active: BubbleEffect(scale: 0.15, offset: distance, opacity: 0, anchor: anchor),
            identity: BubbleEffect(scale: 1, offset: 0, opacity: 1, anchor: anchor)
        )
    }
}

private struct BubbleEffect: ViewModifier {
    let scale: CGFloat
    let offset: CGFloat
    let opacity: Double
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: anchor)
            .offset(x: offset)
            .opacity(opacity)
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

/// The app window's full size, bars included.
private struct WindowSize: Equatable {
    let size: CGSize

    init(_ geometry: GeometryProxy) {
        let insets = geometry.safeAreaInsets
        size = CGSize(
            width: geometry.size.width + insets.leading + insets.trailing,
            height: geometry.size.height + insets.top + insets.bottom
        )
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

extension View {
    /// Room below a page for the tab bar floating over it, so the last rows can scroll clear of it.
    /// Goes on the pages inside each navigation stack: a stack doesn't pass on an inset from outside.
    func clearsTabBar() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: RootView.barInset).allowsHitTesting(false)
        }
    }
}
