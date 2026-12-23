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
    /// The page open from the Settings list. On iPad it shows beside the list, and `settingsPath` holds only
    /// the pages opened from it (IPD-03).
    var settingsPage: SettingsPage?
    /// The day Day view is showing just below its top bar, named by the header above the picker
    /// (DV-01). Nil until Day view reports one, which means today.
    var dayInView: LocalDay?
    /// The week, month or year that fills most of the screen, for the heading (NAV-09). Nil until the
    /// list reports one.
    var overviewInView: OverviewPeriod?
    /// Whether Day view has settled on the day it opens on, so that the welcome can go (LCH-01).
    var dayReady = false
    /// How many times the habits have been replaced by those of a backup.
    var restores = 0
    /// Set when the app was opened from a notification or a link, so the welcome doesn't show (LCH-02).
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

    /// Opens what a widget links to (spec section 6). A link to a habit that is gone opens its screen.
    func open(_ url: URL, store: HabitStore) {
        guard url.scheme == WidgetLink.scheme else { return }
        openedFromNotification = true
        editor = nil
        let parts = url.pathComponents.filter { $0 != "/" }
        let habit = parts.first.flatMap(UUID.init(uuidString:))
        switch url.host() {
        case "log":
            guard let habit, parts.count == 2, let day = Int(parts[1]) else { return }
            habitsPath = []
            period = .day
            pendingLog = PendingLog(habitID: habit, day: LocalDay(daysSinceEpoch: day), slot: nil)
        case "habit":
            guard let habit, store.habit(id: habit) != nil else { return }
            statisticsPath = [HabitRoute(habitID: habit)]
            selection = .statistics
        case "statistics":
            statisticsPath = []
            selection = .statistics
        case "week", "month", "year":
            habitsPath = []
            period = url.host() == "week" ? .week : url.host() == "month" ? .month : .year
            selection = .habits
        default:
            openDay(store.today)
        }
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

    /// Opens a page of Settings.
    func openSettings(_ page: SettingsPage, isWide: Bool) {
        settingsPage = page
        settingsPath = isWide ? NavigationPath() : NavigationPath([page])
        selection = .settings
    }

    /// Back to the Settings list.
    func closeSettingsPages() {
        settingsPath = NavigationPath()
        settingsPage = nil
    }

    /// Closes any open page about a habit, before a restore replaces the habits.
    func closeHabitPages() {
        habitsPath = []
        statisticsPath = []
        dayInView = nil
        overviewInView = nil
        dayRequest = nil
        editingStatistics = false
    }

    /// Back to how the app starts, for Delete all data (SET-01).
    func reset() {
        closeSettingsPages()
        habitsPath = []
        statisticsPath = []
        period = .day
        dayInView = nil
        overviewInView = nil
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
/// - On iPhone, and in a narrow iPad window, `NavigationBar` floats at the bottom of the screen over the
///   pager. The + button is a glass circle beside it, on Habits only (NAV-06). The bar and the button
///   together are as wide as the bar alone on the other screens, so the bottom of the screen looks
///   equally full everywhere (NAV-11). Leaving Habits, the button shrinks back into the bar, and the bar
///   then grows to the right into its place. Going to Habits is the reverse. The bar's left edge never
///   moves.
/// - On iPad the standard TabView draws only its tab bar, at the top of the screen (IPD-01). Its pages are
///   empty and clear, so the pager shows through. The + button floats at the bottom right.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(Appearance.self) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Namespace private var namespace

    @State private var showOnboarding = false
    /// The welcome covers the app from the first frame of a fresh open (LCH-01, LCH-02).
    @State private var showWelcome = AppEnvironment.shared.showsWelcome
    @State private var didLaunch = false
    /// The pager's position: 0 for Statistics, 1 for Habits, 2 for Settings.
    @State private var position: CGFloat = 1
    /// How far the finger has moved the pager, in points.
    @State private var dragOffset: CGFloat = 0
    @State private var logTarget: LogTarget?
    /// Where iPad's tab bar at the top ends.
    @State private var tabBarBottom: CGFloat = 0

    /// How much room the screens leave at the bottom for the navigation bar.
    nonisolated static let barInset: CGFloat = 72
    /// The + button's size, the same height as the navigation bar.
    private static let addSize = NavigationBar.height
    /// The space between the navigation bar and the + button.
    private static let addGap: CGFloat = 8
    /// The width of the navigation bar next to the + button: the width Apple gives a bar with these three
    /// tabs.
    private static let barWidth: CGFloat = 272
    /// The width of the bar on its own (NAV-11).
    private static let fullBarWidth = barWidth + addGap + addSize

    var body: some View {
        @Bindable var shell = shell
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .bottom) {
                // iPadOS's tab bar fills the window, so it goes behind the screens: in front of them, its
                // empty pages would take every tap. The screens start under the bar, so they never cover it.
                if !isCompact { tabBar.ignoresSafeArea(edges: .bottom) }
                pager(width: width)
                    .environment(\.isOverWallpaper, true)
                    // On iPad the screens start under the tab bar at the top (IPD-01).
                    .padding(.top, isCompact ? 0 : max(tabBarBottom - geometry.safeAreaInsets.top, 0))
                    .gesture(screenSwipe(width: width))
                if isCompact { navigationBar(in: geometry) }
            }
            .overlay {
                addButtonLayer(in: geometry)
            }
            .background {
                // The one wallpaper behind every screen. It never moves, so nothing else can show at the
                // edges while screens and pages slide (BG-08). Without a wallpaper it is the background of
                // the screen: Statistics and Settings are grey.
                Color.clear.habitiBackground(grouped: shell.selection != .habits)
                if appearance.showsWallpaper {
                    // Settings has a little more tint. It fades in place instead of sliding with the page,
                    // so there is no edge to see.
                    WallpaperListTint()
                        .opacity(settingsShare(width: width))
                        .ignoresSafeArea()
                }
            }
            .onChange(of: WindowSize(geometry), initial: true) { _, size in
                appearance.windowSize = size.size
            }
        }
        // VoiceOver reads the welcome alone while it covers the app.
        .accessibilityHidden(showWelcome)
        .sheet(item: $shell.editor) { target in
            HabitEditorSheet(target: target, today: store.today)
                .presentationSizing(.form)
                .navigationTransition(.zoom(sourceID: "add", in: namespace))
        }
        .sheet(item: $logTarget) { target in
            LogSheet(target: target)
        }
        .overlay {
            if showWelcome {
                WelcomeView(greeting: settings.greeting, ready: shell.dayReady) {
                    withAnimation(.easeIn(duration: WelcomeView.departure)) { showWelcome = false }
                }
                .transition(.opacity)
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
        // MBG-05: the icon catches up with a wallpaper that a shortcut has set, once the welcome has gone.
        .onChange(of: showWelcome, initial: true) { _, shown in
            appearance.waitsWithIcon = shown
            appearance.updateIcon()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { appearance.updateIcon() }
        }
        // Buttons, switches and the selected tab follow the accent colour (spec 2.4), in sheets too.
        .tint(appearance.accent)
    }

    // MARK: + button

    /// Whether the + button shows: on Habits only (NAV-06).
    private var showsAdd: Bool {
        shell.selection == .habits && shell.habitsPath.isEmpty
    }

    /// On iPhone, and in a narrow iPad window, the navigation bar is at the bottom. On iPad it is at the
    /// top, so the + button floats at the bottom right and nothing changes width.
    private var isCompact: Bool { horizontalSizeClass == .compact }

    /// The centre line of the navigation bar and the + button: they sit 12 points lower than the home
    /// indicator area, as Apple's bar does.
    private static func barCentreY(_ geometry: GeometryProxy) -> CGFloat {
        let bottom = geometry.safeAreaInsets.bottom
        return geometry.size.height + bottom - max(bottom - 12, 8) - addSize / 2
    }

    /// The navigation bar. It makes room for the + button and takes the room back (NAV-11).
    private func navigationBar(in geometry: GeometryProxy) -> some View {
        let full = min(Self.fullBarWidth, geometry.size.width - 16)
        let width = showsAdd ? full - Self.addGap - Self.addSize : full
        return NavigationBar(width: width, selection: shell.selection) { tabSelection.wrappedValue = $0 }
            .animation(barAnimation, value: showsAdd)
            // The left edge stays where it is on every screen.
            .frame(width: full, alignment: .leading)
            .position(x: geometry.size.width / 2, y: Self.barCentreY(geometry))
    }

    /// The bar's slow, gentle spring (NAV-06). Leaving Habits, it starts once the + button has gone, so
    /// the two never overlap (NB2).
    private var barAnimation: Animation {
        let motion: Animation = reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.15)
        return showsAdd ? motion : motion.delay(reduceMotion ? 0.12 : 0.2)
    }

    /// The + button, placed beside the navigation bar. It pops out of the bar's right-hand side as a small
    /// bubble and grows into the button (NAV-06).
    @ViewBuilder
    private func addButtonLayer(in geometry: GeometryProxy) -> some View {
        let size = geometry.size
        let full = min(Self.fullBarWidth, size.width - 16)
        let centre = isCompact
            ? CGPoint(x: (size.width + full - Self.addSize) / 2, y: Self.barCentreY(geometry))
            : CGPoint(x: size.width - 24 - Self.addSize / 2, y: size.height - 24 - Self.addSize / 2)
        // The bubble starts at the bar's right-hand edge, and grows about its own centre.
        let popDistance = isCompact ? Self.addGap + Self.addSize / 2 : 0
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

    /// The bubble grows out once the bar has cleared its place, with a little bounce. Going away, it shrinks
    /// back into the bar quickly, before the bar grows.
    private var addAnimation: Animation {
        if reduceMotion { return showsAdd ? .easeInOut(duration: 0.2).delay(0.15) : .easeInOut(duration: 0.12) }
        return showsAdd
            ? .spring(duration: 0.5, bounce: 0.35).delay(isCompact ? 0.28 : 0)
            : .easeIn(duration: 0.2)
    }

    // MARK: Pager

    /// How much of Settings is on the screen, from 0 to 1.
    private func settingsShare(width: CGFloat) -> Double {
        Double(min(max(position - dragOffset / width - 1, 0), 1))
    }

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

    /// iPadOS's tab bar on its own (IPD-01). Its pages are empty: the screens themselves live in the pager
    /// in front of it.
    private var tabBar: some View {
        TabView(selection: tabSelection) {
            Tab(AppTab.statistics.title, systemImage: AppTab.statistics.symbol, value: AppTab.statistics) {
                clearPage
            }
            Tab(AppTab.habits.title, systemImage: AppTab.habits.symbol, value: AppTab.habits) {
                clearPage
            }
            Tab(AppTab.settings.title, systemImage: AppTab.settings.symbol, value: AppTab.settings) {
                clearPage
            }
        }
        .tabBarMinimizeBehavior(.never)
    }

    private var clearPage: some View {
        Color.clear
            .background(ClearTabPageBackground())
            // A tab's page starts where the tab bar ends.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).minY
            } action: { top in
                if top > 0 { tabBarBottom = top }
            }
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
                if newValue == .settings { shell.closeSettingsPages() }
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
        // On iPad the page is on the right, so its back swipe starts in the middle of the screen.
        isCompact && shell.selection == .settings && !shell.settingsPath.isEmpty ? 28 : 0
    }

    /// Swipes between the three screens (NAV-02). A swipe must travel at least 25% of the screen
    /// width, or be a quick flick. A swipe that starts on a habit row belongs to the row (NAV-04).
    private func screenSwipe(width: CGFloat) -> HorizontalPan {
        HorizontalPan(
            leadingEdgeExclusion: screenSwipeEdgeExclusion,
            onBegan: { value in
                // NAV-04: a swipe to the right that starts on a habit row belongs to the row.
                if swipeEnabled && shell.selection == .habits && shell.period == .day {
                    _ = shell.swipeArbiter.begin(at: value.start, velocity: value.velocity)
                }
                // NAV-12: a swipe that moves the screens is never also a tap.
                return swipeEnabled && !shell.swipeArbiter.isRowSwipe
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
            showOnboarding || showWelcome ? nil : store.celebrations.first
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
/// controller, so that the app's own background shows behind the tab bar.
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
        contentMargins(.bottom, RootView.barInset)
    }
}
