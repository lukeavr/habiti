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
    /// Whether Day view has scrolled so far that no part of today is on the screen, for the Today button (DV-07).
    var isAwayFromToday = false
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
    /// Where the main screens are.
    @ObservationIgnored let motion = PagerMotion()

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
/// - Habits lies at the back. Statistics is pulled over it from the left and Settings from the right, with
///   the corners of the device (NAV-13), underneath the glass navigation bar. A swipe moves the screen with
///   the finger. When the finger lifts, the screen carries on from the same speed and stops at its place
///   without a bounce (NAV-15). Letting go before a quarter of the width, without a flick, takes it back.
///   Tapping a tab moves the screen the same way in about 0.35 seconds, and the glass disc moves in step.
///   The contents give way a little at both ends, and there is no wrap-around. With Reduce Motion on, taps
///   and swipes cross-fade instead (FD11, M2-13 to M2-15).
/// - On iPhone, and in a narrow iPad window, `NavigationBar` floats at the bottom of the screen over the
///   pager. The + button is a glass circle beside it, on Habits only (NAV-06). The bar and the button
///   together are as wide as the bar alone on the other screens, so the bottom of the screen looks
///   equally full everywhere (NAV-11). Leaving Habits, the button shrinks back into the bar, and the bar
///   then grows to the right into its place. Going to Habits is the reverse. The bar's left edge never
///   moves.
/// - On iPad the standard TabView draws only its tab bar, at the top of the screen (IPD-01). It gets no
///   more room than the bar needs, and the screens are behind it. The + button floats at the bottom right.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(Appearance.self) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Namespace private var namespace

    @State private var showOnboarding = false
    /// The welcome covers the app from the first frame of a fresh open (LCH-01, LCH-02).
    @State private var showWelcome = AppEnvironment.shared.showsWelcome
    @State private var isWelcomeUp = false
    @State private var didLaunch = false
    /// Where the screens are. This view never reads their places while drawing, so it isn't drawn again for every
    /// frame of a swipe (NAV-15).
    @State private var motion = AppEnvironment.shared.shell.motion
    @State private var logTarget: LogTarget?
    /// Where iPad's tab bar at the top ends.
    @State private var tabBarBottom: CGFloat = 0

    /// How much room the screens leave at the bottom for the navigation bar.
    nonisolated static let barInset: CGFloat = 72
    /// The + button's size, the same height as the navigation bar.
    private static let addSize = NavigationBar.height
    /// The space between the navigation bar and the + button.
    private static let addGap: CGFloat = 8
    /// The space between the + button and the Today button above it.
    private static let todayGap: CGFloat = 10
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
                ScreenPager(motion: motion, frame: pagerFrame(geometry), selection: shell.selection)
                    .gesture(screenSwipe(width: width))
                if !isCompact {
                    // iPadOS's tab bar would fill the window, and its empty pages would take every tap. So it
                    // only gets the strip at the top that the screens leave free (IPD-01).
                    tabBar
                        .frame(height: tabBarBottom > 0 ? tabBarBottom : 120)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea()
                }
                if isCompact { navigationBar(in: geometry) }
            }
            .overlay {
                addButtonLayer(in: geometry)
            }
            .background {
                CornerProbe { motion.cornerRadius = $0 }
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                ClockColour(isWhite: hasWhiteClock)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .top) { SwipeMeterLabel(meter: motion.meter) }
            #if DEBUG
            .overlay(alignment: .topTrailing) { ScrollHapticLabel() }
            #endif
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
                WelcomeView(
                    greeting: settings.greeting, ready: shell.dayReady, cornerRadius: motion.cornerRadius, isUp: $isWelcomeUp
                ) {
                    showWelcome = false
                }
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                showOnboarding = false
            }
        }
        .fullScreenCover(item: celebration) { celebration in
            let dismiss = { store.celebrations.removeAll { $0.id == celebration.id } }
            Group {
                if celebration.isPerfectDay {
                    PerfectDayCelebrationView(habits: celebration.value, dismiss: dismiss)
                } else {
                    MilestoneCelebrationView(celebration: celebration, dismiss: dismiss)
                }
            }
            // The next one in the queue starts from the beginning.
            .id(celebration.id)
        }
        .onChange(of: shell.selection) { _, selection in
            // A swipe has already sent the screens on their way.
            if motion.destination != selection { move(to: selection) }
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

    /// Whether the Today button shows above the + button (DV-07).
    private var showsToday: Bool {
        showsAdd && shell.period == .day && shell.isAwayFromToday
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
            if showsToday {
                TodayButton(width: Self.addSize) { shell.scrollToNowToken += 1 }
                    .position(x: centre.x, y: centre.y - (Self.addSize + TodayButton.height) / 2 - Self.todayGap)
                    .transition(.opacity)
            }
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
        .animation(.easeInOut(duration: 0.2), value: showsToday)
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

    /// Whether the clock is white, like the text below it.
    private var hasWhiteClock: Bool {
        shell.selection == .habits && shell.habitsPath.isEmpty && !isWelcomeUp ? appearance.usesWhiteText(colorScheme) : colorScheme == .dark
    }

    private func pagerFrame(_ geometry: GeometryProxy) -> PagerFrame {
        PagerFrame(
            window: WindowSize(geometry).size,
            insets: geometry.safeAreaInsets,
            contentTop: isCompact ? 0 : max(tabBarBottom - geometry.safeAreaInsets.top, 0),
            cornerRadius: motion.cornerRadius
        )
    }

    /// Sends the screens on their way. With Reduce Motion on they cross-fade in place (M2-15).
    ///
    /// - Parameter velocity: The finger's speed as it lifted, in screen widths a second.
    private func move(to tab: AppTab, velocity: Double = 0) {
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) { motion.jump(to: tab) }
        } else {
            motion.settle(to: tab, velocity: velocity)
        }
    }

    /// iPadOS's tab bar on its own (IPD-01). Its pages are empty: the screens themselves live in the pager
    /// behind it.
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
                guard swipeEnabled && !shell.swipeArbiter.isRowSwipe else { return false }
                if !reduceMotion { motion.beginDrag(moved: value.translation) }
                return true
            },
            onChanged: { value in
                if shell.swipeArbiter.isRowSwipe {
                    shell.swipeArbiter.changed(value.translation)
                    return
                }
                guard !reduceMotion else { return }
                guard swipeEnabled else {
                    motion.settle(to: shell.selection)
                    return
                }
                motion.drag(to: value.translation, width: value.width)
            },
            onEnded: { value in
                if shell.swipeArbiter.isRowSwipe {
                    shell.swipeArbiter.ended(value.translation, velocity: value.velocity)
                    return
                }
                guard swipeEnabled else {
                    move(to: shell.selection)
                    return
                }
                let travelled = abs(value.translation) > value.width * 0.25
                let flicked = abs(value.velocity) > 700 && (value.velocity > 0) == (value.translation > 0)
                let index = AppTab.screens.firstIndex(of: shell.selection) ?? 1
                // Swiping right (finger moving right) shows the screen on the left.
                let target = value.translation > 0 ? index - 1 : index + 1
                let velocity = Double(value.velocity / max(value.width, 1))
                if (travelled || flicked) && AppTab.screens.indices.contains(target) {
                    store.feedback.play(.selection, settings: settings)
                    move(to: AppTab.screens[target], velocity: velocity)
                    shell.selection = AppTab.screens[target]
                } else {
                    // Let go early: back to where it was.
                    move(to: shell.selection, velocity: velocity)
                }
            },
            onCancelled: {
                let isRowSwipe = shell.swipeArbiter.isRowSwipe
                shell.swipeArbiter.cancelled()
                if !isRowSwipe { move(to: shell.selection) }
            }
        )
    }

    // MARK: Celebrations and notifications

    private var celebration: Binding<Celebration?> {
        Binding {
            showOnboarding || showWelcome ? nil : store.celebrations.first
        } set: { _ in
            // The celebration takes itself out of the queue, so that the next one isn't lost.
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
        motion.jump(to: shell.selection)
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

/// Goes back to now in Day view, from just above the + button (DV-07). It has the glass and the text colour of
/// the navigation bar, so that it reads as well over any wallpaper.
struct TodayButton: View {
    static let height: CGFloat = 40

    let width: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Today")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .frame(width: width, height: Self.height)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityShowsLargeContentViewer { Text("Today") }
        .accessibilityIdentifier("day.todayButton")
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
struct WindowSize: Equatable {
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
