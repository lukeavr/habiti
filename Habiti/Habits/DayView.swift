import HabitiCore
import SwiftData
import SwiftUI

/// What the log screen is open for (spec 4.8).
struct LogTarget: Identifiable {
    let habit: Habit
    let day: LocalDay
    /// The row's slot, for simple habits with several times.
    let slot: WallClockTime?
    /// Opened from "Add note": the note field gets focus.
    let focusNote: Bool
    /// The time of the row it was opened from, in minutes, for the popover on iPad (IPD-04).
    var row = -1

    var id: String { "\(habit.id)-\(day)-\(slot?.description ?? "any")" }
}

/// Day view, the heart of the app (spec 4.4).
///
/// Days are stacked with the past above (DV-06). Today is at the bottom and always open. An earlier day is
/// one row until a tap opens it in place, one day at a time (DV-17). Older days load as the user scrolls up.
struct DayView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    /// How many days before today are loaded.
    @State private var daysLoaded = DayView.daysAtOnce
    /// The earlier day that is open (DV-17).
    @State private var openDay: LocalDay?
    /// Whether the days before today are in the list yet, and whether the view has been shown. Day view
    /// first lays out today alone, then adds the earlier days above it, and appears once today is in
    /// place, so that nothing is seen to scroll (LCH-04).
    @State private var showsEarlier = false
    @State private var isSettled = false
    /// Whether any part of today is on the screen (DV-07).
    @State private var todayVisible = true
    @State private var logTarget: LogTarget?
    @State private var deleteTarget: Habit?
    /// Where each loaded day starts, to find the day just below the top bar (DV-01).
    @State private var dayStarts = DayStarts()
    /// The height between the top bar and the tab bar.
    @State private var viewport: CGFloat = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let clock = settings.clock
            let today = clock.habitDay(containing: context.date)
            let now = clock.wallClock(at: context.date).time
            content(today: today, now: now)
        }
        // On iPad the log screen is a popover from the habit's row instead (IPD-04).
        .sheet(item: horizontalSizeClass == .regular ? .constant(nil) : $logTarget) { target in
            LogSheet(target: target)
                .environment(\.isOverWallpaper, false)
                .onCard()
        }
        .confirmationDialog(
            deleteTarget.map { String(localized: "Delete \($0.name)?") } ?? "",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { habit in
            Button("Delete", role: .destructive) {
                withAnimation { store.delete(habit) }
            }
            Button("Archive instead") {
                withAnimation { store.archive(habit) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its history will be deleted on all your devices. Archive keeps the history.")
        }
    }

    @ViewBuilder
    private func content(today: LocalDay, now: WallClockTime) -> some View {
        if habits.isEmpty {
            // DV-10: empty states (design section 11.3).
            ContentUnavailableView {
                Label("No habits yet", systemImage: "checkmark.circle")
            } description: {
                Text("Tap + to add your first habit.")
            } actions: {
                Button("Add a habit") {
                    shell.editor = .new(HabitDraft(today: today))
                }
                .buttonStyle(.glassProminent)
            }
            .accessibilityIdentifier("day.empty")
            .onAppear(perform: startAgain)
        } else if habits.allSatisfy({ !$0.isActive }) {
            ContentUnavailableView {
                Label("All your habits are archived", systemImage: "archivebox")
            } description: {
                Text("Restore one in Settings › Habits, or tap + to add a new habit.")
            } actions: {
                Button("Show archived") {
                    shell.openSettings(.habits, isWide: horizontalSizeClass == .regular)
                }
                .buttonStyle(.glassProminent)
            }
            .onAppear(perform: startAgain)
        } else {
            timeline(today: today, now: now)
        }
    }

    /// With no habits to show there is no list. The next one opens on today, like a fresh open.
    private func startAgain() {
        showsEarlier = false
        isSettled = false
        openDay = nil
        shell.isAwayFromToday = false
        shell.dayReady = true
    }

    private func timeline(today: LocalDay, now: WallClockTime) -> some View {
        let histories = store.histories(of: habits)
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        let planned = habits.map { $0.planned(from: histories[$0.id]!) }
        let earliest = habits.map { LocalDay(number: $0.startDay) }.min() ?? today
        let firstDay = showsEarlier ? max(today.adding(days: -daysLoaded), min(earliest, today)) : today
        let days = (0...firstDay.days(until: today)).map { firstDay.adding(days: $0) }

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if firstDay > earliest && showsEarlier {
                        // Loads older days on demand as the user scrolls up (DV-06). It is in the list
                        // before the view is shown, so that it doesn't push today down afterwards.
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding()
                            .onAppear {
                                dayStarts.showsProgress = true
                                if isSettled { loadEarlierDays() }
                            }
                            .onDisappear { dayStarts.showsProgress = false }
                    }
                    ForEach(days, id: \.self) { day in
                        let plan = DayPlanner.plan(day: day, today: today, habits: planned, dayStart: settings.dayStart(of: day))
                        VStack(alignment: .leading, spacing: 0) {
                            if day == today {
                                // DV-06: a line starts today.
                                TodayDivider()
                            } else {
                                PastDayRow(
                                    day: day,
                                    today: today,
                                    plan: plan,
                                    doneCount: plan.due.count { histories[$0]?.progress(on: day).isComplete == true },
                                    score: store.overview(of: day, today: today).score ?? 0,
                                    isOpen: day == openDay
                                ) {
                                    toggle(day, today: today, proxy: proxy)
                                }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dayStarts.rowHeight = $0 }
                                .id(Self.rowID(day))
                            }
                            if day == today || day == openDay {
                                DaySection(
                                    day: day,
                                    today: today,
                                    now: day == today ? now : nil,
                                    plan: plan,
                                    habits: byID,
                                    histories: histories,
                                    logTarget: $logTarget,
                                    delete: { deleteTarget = $0 },
                                    nowMoved: { dayStarts.now = $0 }
                                )
                                .padding(.top, day == today ? 0 : 10)
                                .transition(.opacity)
                            }
                        }
                        .onAppear { dayStarts.laidOut.insert(day) }
                        .onDisappear { dayStarts.laidOut.remove(day) }
                        .coordinateSpace(.named(DayView.daySpace))
                        // The fixed size stops a slightly taller day from being squeezed to fit.
                        .fixedSize(horizontal: false, vertical: true)
                        // Today fills the screen even with a few habits, so opening the app shows
                        // the line that starts today directly under the top bar (LCH-04).
                        .frame(minHeight: day == today ? viewport : nil, alignment: .top)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .global).minY
                        } action: { start in
                            dayStarts.set(start, for: day)
                            dayStarts.reported[day] = start
                            if dayStarts.snapDay == day { tapIfSnapped() }
                            updateDayInView(today: today)
                        }
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .named(DayView.listSpace)).minY
                        } action: { place in
                            dayStarts.places[day] = place
                        }
                        .modifier(ScreenPresence(isTracked: day == today, isVisible: $todayVisible))
                        .id(day)
                    }
                }
                .coordinateSpace(.named(DayView.listSpace))
                .padding(.bottom, DayView.bottomPadding)
            }
            .scrollTargetBehavior(DayLineSnapping(dayStarts: dayStarts))
            .onGeometryChange(for: CGFloat.self) { proxy in
                // The scroll view starts just below the top bar.
                proxy.frame(in: .global).minY
            } action: { top in
                let start = dayStarts.starts[today]
                let todayWasAtTop = start.map { abs($0 - dayStarts.visibleTop) < 4 } ?? false
                dayStarts.visibleTop = top
                if todayWasAtTop {
                    // A banner came or went: today stays just below the top bar instead of under it.
                    proxy.scrollTo(today, anchor: .top)
                    land(on: today)
                } else {
                    updateDayInView(today: today)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                viewport = height
                dayStarts.viewport = height
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, height in
                dayStarts.contentHeight = height
            }
            .onScrollPhaseChange { _, phase in
                if phase == .tracking || phase == .interacting { dayStarts.isMoved = true }
                switch phase {
                case .interacting:
                    dayStarts.isScrolledByUser = true
                    dayStarts.snapDay = nil
                    dayStarts.hasTapped = false
                case .animating:
                    dayStarts.isScrolledByUser = false
                case .idle where dayStarts.isScrolledByUser:
                    dayStarts.isScrolledByUser = false
                    tapIfSnapped()
                    dayStarts.snapDay = nil
                    settleOnNearbyLine(proxy: proxy)
                default:
                    break
                }
            }
            .defaultScrollAnchor(.top, for: .initialOffset)
            // Days added above today, and heights worked out while scrolling up, don't move what is in view.
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .opacity(isSettled ? 1 : 0)
            // Away from the screen the list can't be scrolled to a place, as after a restore in Settings.
            .modifier(WhileOnHabits {
                await open(earliest: earliest, today: today, proxy: proxy)
            })
            // Faster over the rows of closed days than over the habits of an open one.
            .modifier(ScrollTicks {
                let day = dayStarts.atTop
                return day == today || day != nil && day == openDay ? .open : .closedDays
            })
            .onChange(of: shell.dayRequest) {
                guard isSettled else { return }
                showRequestedDay(earliest: earliest, today: today, proxy: proxy)
            }
            .onChange(of: shell.scrollToNowToken) {
                scrollToNow(today: today, proxy: proxy)
            }
            // DV-07: the Today button shows when no part of today is on the screen. It is beside the bar, in RootView.
            .onChange(of: !todayVisible && isSettled, initial: true) { _, isAway in
                shell.isAwayFromToday = isAway
            }
        }
    }

    static let nowID = "now"
    /// How many earlier days are added to the list at a time. Most are one row, so this is a few screens.
    private static let daysAtOnce = 28
    /// The row of an earlier day, without the habits that open under it.
    private static func rowID(_ day: LocalDay) -> String { "row-\(day)" }
    /// The coordinates of one day's content.
    nonisolated static let daySpace = "day"
    /// The coordinates of the whole list of days.
    nonisolated static let listSpace = "days"
    /// The space under today.
    nonisolated static let bottomPadding: CGFloat = 24

    /// Adds older days at the top of the list (DV-06).
    private func loadEarlierDays() {
        dayStarts.forgetHiddenPlaces()
        daysLoaded += Self.daysAtOnce
    }

    /// Finishes the snapping of DV-16 for a day that wasn't laid out yet when the finger left the list, such
    /// as after a long flick: its place wasn't known then. Most of the time there is nothing left to do.
    private func settleOnNearbyLine(proxy: ScrollViewProxy) {
        #if DEBUG
        // Lets a test see where the scrolling itself stops.
        if ProcessInfo.processInfo.arguments.contains("-onlySnapping") { return }
        #endif
        guard let day = dayStarts.atTop, let place = dayStarts.places[day], let start = dayStarts.starts[day] else { return }
        let lines = dayStarts.starts.mapValues { Double(place + $0 - start) }
        let stopped = Double(place - (start - dayStarts.visibleTop))
        guard let line = dayStarts.line(near: stopped, lines: lines) else { return }
        dayStarts.snapDay = line.day
        guard abs(line.place - stopped) >= 1 else {
            // It is there already. After a flick to days that weren't laid out yet, nobody knew that before.
            tapIfSnapped()
            dayStarts.snapDay = nil
            return
        }
        withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(line.day, anchor: .top) }
    }

    /// HAP-07: a faint tap when the line that the list settles on reaches the top bar.
    private func tapIfSnapped() {
        guard let day = dayStarts.snapDay, let start = dayStarts.reported[day], abs(start - dayStarts.visibleTop) < 1.5 else { return }
        dayStarts.snapDay = nil
        guard !dayStarts.hasTapped else { return }
        dayStarts.hasTapped = true
        store.feedback.play(.snap, settings: settings)
    }

    /// Opens an earlier day in place, or closes it. Only one is open at a time (DV-17). The row that was tapped
    /// stays where it is on the screen, whatever opens or closes above it.
    private func toggle(_ day: LocalDay, today: LocalDay, proxy: ScrollViewProxy) {
        dayStarts.isMoved = true
        dayStarts.forgetHiddenPlaces()
        let place = dayStarts.reported[day].map { max($0 - dayStarts.visibleTop, 0) }
        // scrollTo leaves out the margin that keeps the last rows above the bottom bar.
        let room = viewport - RootView.barInset - dayStarts.rowHeight
        withAnimation(.snappy) {
            openDay = openDay == day ? nil : day
            if let place, room > 0 {
                proxy.scrollTo(Self.rowID(day), anchor: UnitPoint(x: 0.5, y: min(place / room, 1)))
            }
        }
        updateDayInView(today: today)
    }

    /// DV-07: back to now. From far away today isn't laid out yet, so it goes to the day first.
    private func scrollToNow(today: LocalDay, proxy: ScrollViewProxy) {
        dayStarts.isMoved = true
        if !todayVisible {
            proxy.scrollTo(today, anchor: .bottom)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                showNow(today: today, proxy: proxy)
            }
        } else {
            withAnimation(.snappy) { showNow(today: today, proxy: proxy) }
        }
    }

    /// Puts the current time in the middle of the screen. Early in the day that would show the end of
    /// yesterday above it, so today starts at the top instead (DV-07).
    private func showNow(today: LocalDay, proxy: ScrollViewProxy) {
        if let now = dayStarts.now, now < viewport / 2 {
            proxy.scrollTo(today, anchor: .top)
        } else {
            proxy.scrollTo(DayView.nowID, anchor: .center)
        }
        // Today is at or above the top bar either way.
        land(on: today)
    }

    /// Opens on today, with the line that starts it directly under the top bar, or on the day tapped in
    /// another view (LCH-04, M3-02). The list stays hidden until the day is in place.
    private func open(earliest: LocalDay, today: LocalDay, proxy: ScrollViewProxy) async {
        // The view also comes back when Habit detail closes, and is then left as it was.
        guard !isSettled else { return }
        if let requested = shell.dayRequest {
            shell.dayRequest = nil
            let day = min(max(requested, earliest), today)
            daysLoaded = max(daysLoaded, day.days(until: today) + 7)
            openDay = day == today ? nil : day
            showsEarlier = true
            await settle(on: day, proxy: proxy)
        } else {
            await settle(on: today, proxy: proxy)
            let height = dayStarts.contentHeight
            showsEarlier = true
            await settle(on: today, grownFrom: earliest < today ? height : nil, proxy: proxy)
        }
        // The user went to another screen meanwhile: it opens when they come back.
        guard !Task.isCancelled else { return }
        isSettled = true
        shell.dayReady = true
        // Few enough rows that the start of the list is in view already.
        if dayStarts.showsProgress { loadEarlierDays() }
        await hold(shell.dayInView ?? today, proxy: proxy)
    }

    /// Keeps the day in place for a few seconds after the view has appeared, while the list still works out the
    /// heights of the days above it. A finger on the list ends it.
    private func hold(_ day: LocalDay, proxy: ScrollViewProxy) async {
        dayStarts.isMoved = false
        let end = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled, !dayStarts.isMoved else { return }
            guard let start = dayStarts.reported[day] else { continue }
            if abs(start - dayStarts.visibleTop) >= 1 {
                proxy.scrollTo(day, anchor: .top)
                land(on: day)
            } else if shell.dayInView != day {
                // The day is in place, but one above it reported a place it only had for a moment.
                land(on: day)
            }
        }
    }

    /// Waits until `day` starts exactly at the top bar and stays there. The list works out the heights of
    /// the days above as it goes, so the position is checked against where the day really is, instead of
    /// being set a fixed number of times. It gives up after about a second.
    ///
    /// - Parameter height: The height of the list before days were added to it. Until it has changed, the
    ///   places are still those from before.
    private func settle(on day: LocalDay, grownFrom height: CGFloat? = nil, proxy: ScrollViewProxy) async {
        proxy.scrollTo(day, anchor: .top)
        var steady = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(16))
            if Task.isCancelled { return }
            if viewport > 0, dayStarts.contentHeight != height, let start = dayStarts.reported[day], abs(start - dayStarts.visibleTop) < 1 {
                steady += 1
                if steady == 3 { break }
            } else {
                steady = 0
                proxy.scrollTo(day, anchor: .top)
            }
        }
        land(on: day)
    }

    /// Scrolls to the day tapped in Week, Month, Year or Habit detail, loading it first if needed.
    private func showRequestedDay(earliest: LocalDay, today: LocalDay, proxy: ScrollViewProxy) {
        guard let requested = shell.dayRequest else { return }
        shell.dayRequest = nil
        dayStarts.isMoved = true
        let day = min(max(requested, earliest), today)
        guard day != today else {
            scrollToNow(today: today, proxy: proxy)
            return
        }
        daysLoaded = max(daysLoaded, day.days(until: today) + 7)
        dayStarts.forgetHiddenPlaces()
        openDay = day
        Task { @MainActor in
            await settle(on: day, proxy: proxy)
        }
    }

    /// Names a day the view has just jumped to, and forgets where the days were before the jump.
    private func land(on day: LocalDay) {
        dayStarts.starts = [day: dayStarts.visibleTop]
        if shell.dayInView != day { shell.dayInView = day }
    }

    /// DV-01: the header above the picker names the open earlier day until today reaches the top bar. The
    /// days that are only a row say themselves how they went.
    private func updateDayInView(today: LocalDay) {
        let isAtToday = dayStarts.starts[today].map { $0 <= dayStarts.visibleTop + 4 } ?? false
        let day = isAtToday ? today : openDay ?? today
        if day != shell.dayInView { shell.dayInView = day }
    }
}

/// Where each day starts on the screen. A plain class, so recording positions while
/// scrolling doesn't redraw the view.
final class DayStarts {
    var starts: [LocalDay: CGFloat] = [:]

    /// Days out of view don't report where they are, so a day recorded on the wrong side of this one
    /// is out of date, and is forgotten until it is laid out again.
    func set(_ start: CGFloat, for day: LocalDay) {
        starts = starts.filter { $0.key < day ? $0.value < start : $0.value > start }
        starts[day] = start
    }

    /// The last day that starts at or above the top bar.
    var atTop: LocalDay? { starts.filter { $0.value <= visibleTop + 4 }.keys.max() }

    /// The days that are laid out now.
    var laidOut: Set<LocalDay> = []
    /// The height of the row of an earlier day.
    var rowHeight: CGFloat = 0

    /// The last place each day reported, for checking a jump against.
    var reported: [LocalDay: CGFloat] = [:]
    var visibleTop: CGFloat = 0
    /// The height of the whole list.
    var contentHeight: CGFloat = 0
    /// Whether the user, or a jump to another day, has moved the list since it appeared.
    var isMoved = false
    /// Whether the spinner above the oldest loaded day is laid out.
    var showsProgress = false
    /// How far down today the current-time line is.
    var now: CGFloat?
    /// How far down the list each day starts, for snapping (DV-16).
    var places: [LocalDay: CGFloat] = [:]
    /// Days that aren't laid out don't say so when they move, so their places are forgotten before the list
    /// changes above or below them.
    func forgetHiddenPlaces() {
        places = places.filter { laidOut.contains($0.key) }
    }

    /// The height between the top bar and the tab bar.
    var viewport: CGFloat = 0
    /// Whether the list is moving because the user scrolled it, rather than a jump to a day.
    var isScrolledByUser = false
    /// The day whose line the list is settling on, until it is there (HAP-07).
    var snapDay: LocalDay?
    /// Whether this scroll has had its tap. Each has one at most.
    var hasTapped = false

    /// The date line that the list should settle on when it is about to stop at `place`.
    func line(near place: Double, lines: [LocalDay: Double]) -> (day: LocalDay, place: Double)? {
        guard viewport > 0 else { return nil }
        return DayLines.line(near: place, lines: lines, end: Double(contentHeight - viewport), spareAtEnd: Double(DayView.bottomPadding))
    }
}

/// Gently settles Day view with a day directly under the top bar, when scrolling would stop close to where one
/// starts: the row of an earlier day, open or closed, or the line that starts today (DV-16). It changes where the scroll slows down to, so there is no second movement.
struct DayLineSnapping: ScrollTargetBehavior {
    let dayStarts: DayStarts

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // Jumps to a day, and opening on today, already go to the right place.
        guard dayStarts.isScrolledByUser else { return }
        let lines = dayStarts.places.mapValues { Double($0) }
        let line = dayStarts.line(near: Double(target.rect.minY), lines: lines)
        dayStarts.snapDay = line?.day
        guard let line else { return }
        target.rect.origin.y = CGFloat(line.place)
    }
}

/// Does something when Habits becomes the selected screen. It is on its own because the list of days would
/// otherwise be worked out again for every change of screen, just as the finger lifts (NAV-15).
private struct WhileOnHabits: ViewModifier {
    let action: () async -> Void
    @Environment(ShellState.self) private var shell

    init(_ action: @escaping () async -> Void) { self.action = action }

    func body(content: Content) -> some View {
        let isSelected = shell.selection == .habits
        content.task(id: isSelected) {
            if isSelected { await action() }
        }
    }
}

/// Keeps track of whether one day is on the screen. The list removes days far out of view, which counts
/// as leaving the screen.
private struct ScreenPresence: ViewModifier {
    let isTracked: Bool
    @Binding var isVisible: Bool

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.001) { visible in
                if isTracked { isVisible = visible }
            }
            .onDisappear {
                if isTracked { isVisible = false }
            }
    }
}

/// The line that starts today in the Day view timeline (DV-06): the word and a hairline.
struct TodayDivider: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Today")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.habitiOnWallpaper)
                .wallpaperShade()
                .fixedSize()
            Rectangle()
                .fill(.separator)
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Today"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("day.line.today")
    }
}

/// An earlier day as one row: how much was done, the date and the count. A tap opens it or closes it (DV-17).
struct PastDayRow: View {
    let day: LocalDay
    let today: LocalDay
    let plan: DayPlan
    let doneCount: Int
    /// The day score, which also counts habits that were partly done.
    let score: Double
    let isOpen: Bool
    let toggle: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isPerfect: Bool { !plan.due.isEmpty && doneCount == plan.due.count }
    /// A day on which nothing was due has nothing to open.
    private var hasRows: Bool { !plan.anyTime.isEmpty || !plan.timed.isEmpty }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                CompletionCircle(fraction: score, complete: isPerfect, size: 22)
                let large = typeSize.isAccessibilitySize
                let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if !large { Spacer(minLength: 0) }
                    Text(summary)
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.habitiSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.habitiSecondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .opacity(hasRows ? 1 : 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 46)
            .habitCard(tint: isPerfect ? Color.habitiAccent : nil)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!hasRows)
        .onCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Wording.dayTitle(day) + ", " + summary))
        .accessibilityValue(hasRows ? (isOpen ? Text("Expanded") : Text("Collapsed")) : Text(verbatim: ""))
        .accessibilityAddTraits(hasRows ? [.isHeader, .isButton] : .isHeader)
        .accessibilityAction { if hasRows { toggle() } }
        .accessibilityIdentifier("day.past.\(day)")
    }

    private var title: String {
        day == today.adding(days: -1) ? String(localized: "Yesterday") : Wording.dayHeading(day)
    }

    private var summary: String {
        if plan.due.isEmpty { return String(localized: "Nothing was due.") }
        return isPerfect ? String(localized: "All \(plan.due.count) done") : String(localized: "\(doneCount) of \(plan.due.count) done")
    }
}

/// The body of one day: Any time, the timeline and, on today only, Not due today.
struct DaySection: View {
    let day: LocalDay
    let today: LocalDay
    let now: WallClockTime?
    let plan: DayPlan
    let habits: [UUID: Habit]
    let histories: [UUID: HabitHistory]
    @Binding var logTarget: LogTarget?
    let delete: (Habit) -> Void
    let nowMoved: (CGFloat) -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showNotDue = false

    var body: some View {
        let items = TimelineLayout.layout(
            times: plan.timed.map(\.time),
            dayStart: settings.dayStart(of: day),
            now: now
        )
        VStack(alignment: .leading, spacing: 8) {
            if now != nil && !items.contains(where: Self.holdsNow) {
                nowMarker
            }

            if !plan.anyTime.isEmpty {
                Text("Any time")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.habitiOnWallpaper)
                    .wallpaperShade()
                    .padding(.top, 4)
                ForEach(plan.anyTime, id: \.self) { id in
                    row(id, slot: .some(nil))
                }
            }

            if !plan.timed.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        timelineItem(item)
                    }
                }
                .padding(.top, plan.anyTime.isEmpty ? 0 : 8)
            }

            if !plan.notDue.isEmpty {
                // DV-12: on today only, the other active habits, which can still be logged.
                DisclosureGroup(isExpanded: $showNotDue) {
                    VStack(spacing: 8) {
                        ForEach(plan.notDue, id: \.self) { id in
                            row(id, slot: nil)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("Not due today (\(plan.notDue.count))")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.habitiOnWallpaper)
                        .wallpaperShade()
                }
                .padding(.top, 12)
                .accessibilityIdentifier("day.notDue")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    private static func holdsNow(_ item: TimelineItem) -> Bool {
        switch item {
        case .now: return true
        case .quiet(_, let containsNow): return containsNow
        default: return false
        }
    }

    @ViewBuilder
    private func row(_ id: UUID, slot: WallClockTime??) -> some View {
        if let habit = habits[id], let history = histories[id] {
            HabitRow(
                habit: habit,
                history: history,
                day: day,
                today: today,
                slot: slot,
                openLog: { logSlot, focusNote in
                    logTarget = LogTarget(habit: habit, day: day, slot: logSlot, focusNote: focusNote, row: slotOfRow(slot))
                },
                delete: { delete(habit) }
            )
            .popover(item: popover(for: habit, row: slotOfRow(slot))) { target in
                LogSheet(target: target)
                    .frame(minWidth: 380, idealWidth: 400, minHeight: 460, idealHeight: 520)
                    .environment(\.isOverWallpaper, false)
            }
            .onCard()
        }
    }

    /// The log screen, when it was opened from this row on iPad (IPD-04). On iPhone it is a sheet.
    private func popover(for habit: Habit, row: Int) -> Binding<LogTarget?> {
        // Read here rather than in the binding, so that the row is drawn again when it changes.
        let target = logTarget
        let isHere = horizontalSizeClass == .regular && target?.habit.id == habit.id && target?.day == day && target?.row == row
        return Binding {
            isHere ? target : nil
        } set: { new in
            if new == nil { logTarget = nil }
        }
    }

    /// Tells apart the rows of a habit with several times.
    private func slotOfRow(_ slot: WallClockTime??) -> Int { (slot ?? nil)?.minutesSinceMidnight ?? -1 }

    @ViewBuilder
    private func timelineItem(_ item: TimelineItem) -> some View {
        switch item {
        case .group(let time):
            // At accessibility text sizes the time goes above the rows, which then have the full width
            // (ACC-01).
            let large = typeSize.isAccessibilitySize
            let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                Text(time.formatted)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.habitiOnWallpaper)
                    .wallpaperShade()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: large ? nil : 56, alignment: .leading)
                    .padding(.top, large ? 4 : 18)
                VStack(spacing: 8) {
                    if let group = plan.timed.first(where: { $0.time == time }) {
                        ForEach(group.habitIDs, id: \.self) { id in
                            row(id, slot: .some(time))
                        }
                    }
                }
            }
        case .gap(let minutes):
            // The timeline grows with the gap, so rows never overlap or shrink (DV-03, FD5).
            Color.clear.frame(height: min(max(CGFloat(minutes) * 0.4, 8), 60))
        case .quiet(let hours, let containsNow):
            quietHours(hours, now: containsNow ? now : nil)
                .background {
                    if containsNow { nowAnchor }
                }
        case .now(let time):
            NowLine(time: time)
                .padding(.vertical, 6)
                .background { nowAnchor }
        }
    }

    /// "3 quiet hours" with a dotted line beside it (DV-11), under the current time when that falls in it. A tap
    /// on it does nothing.
    private func quietHours(_ hours: Int, now: WallClockTime?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let now { NowLine(time: now) }
            HStack(spacing: 8) {
                if !typeSize.isAccessibilitySize { Color.clear.frame(width: 56, height: 1) }
                Text("\(hours) quiet hours")
                    .font(.caption)
                    .foregroundStyle(Color.habitiOnWallpaper)
                    .wallpaperShade()
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                DottedLine()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(hours) quiet hours"))
            .accessibilityAddTraits(.isStaticText)
        }
        .padding(.vertical, 8)
    }

    /// Where Day view scrolls to for "now" (DV-07).
    private var nowAnchor: some View {
        Color.clear
            .id(DayView.nowID)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .named(DayView.daySpace)).midY
            } action: { position in
                nowMoved(position)
            }
    }

    private var nowMarker: some View {
        Color.clear
            .frame(height: 1)
            .background { nowAnchor }
    }
}

/// The current time: a thin line with the time beside it, under the times of the habits (DV-03). It is in the
/// accent colour, or over a wallpaper in the colour of the text there, which stands out more.
struct NowLine: View {
    let time: WallClockTime
    @Environment(Appearance.self) private var appearance
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            Text(time.formatted)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(appearance.showsWallpaper ? Color.primary : Color.habitiAccent)
                .wallpaperShade()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: typeSize.isAccessibilitySize ? nil : 56, alignment: .leading)
            Capsule()
                .fill(appearance.showsWallpaper ? Color.primary : Color.habitiAccent)
                .frame(height: 2)
                .wallpaperShade()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Now, \(time.formatted)"))
    }
}

struct DottedLine: View {
    var body: some View {
        Line()
            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
            .foregroundStyle(.tertiary)
            .frame(height: 2)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}
