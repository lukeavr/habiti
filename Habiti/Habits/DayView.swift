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

    var id: String { "\(habit.id)-\(day)-\(slot?.description ?? "any")" }
}

/// Day view, the heart of the app (spec 4.4).
///
/// Days are stacked with the past above (DV-06). Today is at the bottom and older days load as the
/// user scrolls up. Each day's header stays pinned under the top bar while its day is in view.
struct DayView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    /// How many days before today are loaded.
    @State private var daysLoaded = 7
    @State private var nowVisible = true
    @State private var expandedQuiet: [LocalDay: Set<Int>] = [:]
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
        .sheet(item: $logTarget) { target in
            LogSheet(target: target)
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
        } else if habits.allSatisfy({ !$0.isActive }) {
            ContentUnavailableView {
                Label("All your habits are archived", systemImage: "archivebox")
            } description: {
                Text("Restore one in Settings › Habits, or tap + to add a new habit.")
            } actions: {
                Button("Show archived") {
                    shell.settingsPath = NavigationPath([SettingsPage.habits])
                    shell.selection = .settings
                }
                .buttonStyle(.glassProminent)
            }
        } else {
            timeline(today: today, now: now)
        }
    }

    private func timeline(today: LocalDay, now: WallClockTime) -> some View {
        let histories = store.histories(of: habits)
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        let planned = habits.map { $0.planned(from: histories[$0.id]!) }
        let earliest = habits.map { LocalDay(number: $0.startDay) }.min() ?? today
        let firstDay = max(today.adding(days: -daysLoaded), min(earliest, today))
        let days = (0...firstDay.days(until: today)).map { firstDay.adding(days: $0) }

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if firstDay > earliest {
                        // Loads older days on demand as the user scrolls up (DV-06).
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding()
                            .onAppear { daysLoaded += 14 }
                    }
                    ForEach(days, id: \.self) { day in
                        let plan = DayPlanner.plan(day: day, today: today, habits: planned, dayStart: settings.dayStart(of: day))
                        VStack(alignment: .leading, spacing: 0) {
                            // DV-06: a date line between days. The header above the picker names the
                            // day in view (DV-01).
                            DayDivider(day: day, today: today)
                            DaySection(
                                day: day,
                                today: today,
                                now: day == today ? now : nil,
                                plan: plan,
                                habits: byID,
                                histories: histories,
                                expanded: Binding(
                                    get: { expandedQuiet[day] ?? [] },
                                    set: { expandedQuiet[day] = $0 }
                                ),
                                openLog: { habit, slot, focusNote in
                                    logTarget = LogTarget(habit: habit, day: day, slot: slot, focusNote: focusNote)
                                },
                                delete: { deleteTarget = $0 },
                                nowVisible: $nowVisible,
                                nowMoved: { dayStarts.now = $0 }
                            )
                        }
                        .coordinateSpace(.named(DayView.daySpace))
                        // The fixed size stops a slightly taller day from being squeezed to fit.
                        .fixedSize(horizontal: false, vertical: true)
                        // Today fills the screen even with a few habits, so opening the app shows
                        // today, and its date in the header, instead of the end of yesterday (LCH-03).
                        .frame(minHeight: day == today ? viewport : nil, alignment: .top)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .global).minY
                        } action: { start in
                            dayStarts.set(start, for: day)
                            updateDayInView()
                        }
                        .id(day)
                    }
                }
                .padding(.bottom, 24)
            }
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
                    updateDayInView()
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                viewport = height
                // A banner that appears while the app opens makes the space smaller: line up again.
                if dayStarts.isOpening { showNow(today: today, proxy: proxy) }
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onAppear {
                // LCH-03: open on today, scrolled so the current time is in view, or on the day tapped
                // in another view (M3-02).
                if shell.dayRequest != nil {
                    showRequestedDay(earliest: earliest, today: today, proxy: proxy)
                } else {
                    Task { @MainActor in
                        // Older days load above today just after the first layout, so the position is
                        // set again once they are in place.
                        dayStarts.isOpening = true
                        for _ in 0..<6 {
                            showNow(today: today, proxy: proxy)
                            try? await Task.sleep(for: .milliseconds(60))
                        }
                        try? await Task.sleep(for: .milliseconds(600))
                        dayStarts.isOpening = false
                    }
                }
            }
            .onChange(of: shell.dayRequest) {
                showRequestedDay(earliest: earliest, today: today, proxy: proxy)
            }
            .onChange(of: shell.scrollToNowToken) {
                scrollToNow(today: today, proxy: proxy)
            }
            .overlay(alignment: .topTrailing) {
                if !nowVisible {
                    // DV-07: the Today button, shown when today is out of view.
                    Button("Today") {
                        scrollToNow(today: today, proxy: proxy)
                    }
                    .buttonStyle(.glass)
                    .padding(.trailing, 16)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .scale))
                    .accessibilityIdentifier("day.todayButton")
                }
            }
            .animation(.snappy, value: nowVisible)
        }
    }

    static let nowID = "now"
    /// The coordinates of one day's content.
    static let daySpace = "day"

    /// DV-07: back to now. From far away today isn't laid out yet, so it goes to the day first.
    private func scrollToNow(today: LocalDay, proxy: ScrollViewProxy) {
        if (shell.dayInView ?? today).days(until: today) > 2 {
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
    /// yesterday above it, so today starts at the top instead (LCH-03).
    private func showNow(today: LocalDay, proxy: ScrollViewProxy) {
        if let now = dayStarts.now, now < viewport / 2 {
            proxy.scrollTo(today, anchor: .top)
        } else {
            proxy.scrollTo(DayView.nowID, anchor: .center)
        }
        // Today is at or above the top bar either way.
        land(on: today)
    }

    /// Scrolls to the day tapped in Week, Month, Year or Habit detail, loading it first if needed.
    private func showRequestedDay(earliest: LocalDay, today: LocalDay, proxy: ScrollViewProxy) {
        guard let requested = shell.dayRequest else { return }
        shell.dayRequest = nil
        let day = min(max(requested, earliest), today)
        guard day != today else {
            scrollToNow(today: today, proxy: proxy)
            return
        }
        nowVisible = false
        daysLoaded = max(daysLoaded, day.days(until: today) + 7)
        Task { @MainActor in
            // The list works out the heights of the days in between as it goes, so the position is
            // set again once they have been laid out.
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(day, anchor: .top)
                land(on: day)
            }
        }
    }

    /// Names a day the view has just jumped to, and forgets where the days were before the jump.
    private func land(on day: LocalDay) {
        dayStarts.starts = [day: dayStarts.visibleTop]
        if shell.dayInView != day { shell.dayInView = day }
    }

    /// DV-01: the day whose rows sit just below the top bar is the day in view, as a pinned header
    /// would show it. The header above the picker names it.
    private func updateDayInView() {
        let line = dayStarts.visibleTop + 4
        let day = dayStarts.starts.filter { $0.value <= line }.max { $0.key < $1.key }?.key
        if let day, day != shell.dayInView {
            shell.dayInView = day
        }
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

    var visibleTop: CGFloat = 0
    /// How far down today the current-time line is.
    var now: CGFloat?
    /// True for a moment after Day view appears, while it settles on today.
    var isOpening = false
}

/// The header above the Day, Week, Month and Year picker in Day view: the date of the day in view
/// and its progress (DV-01). It names today until the user scrolls back into an earlier day.
struct DayHeader: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    /// One point larger than the system's Title 2 style, and scaled with Dynamic Type like it.
    @ScaledMetric(relativeTo: .title2) private var dateSize: CGFloat = 23

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = settings.clock.habitDay(containing: context.date)
            let day = min(shell.dayInView ?? today, today)
            content(day: day, today: today)
        }
    }

    private func content(day: LocalDay, today: LocalDay) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Wording.dayTitle(day))
                .font(.system(size: dateSize, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if habits.contains(where: \.isActive) {
                summary(day: day, today: today)
                    .font(.subheadline)
                    .foregroundStyle(Color.habitiSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: day)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(day == today ? "day.header.today" : "day.header")
    }

    private func summary(day: LocalDay, today: LocalDay) -> Text {
        let histories = store.histories(of: habits)
        let planned = habits.map { $0.planned(from: histories[$0.id]!) }
        let plan = DayPlanner.plan(day: day, today: today, habits: planned, dayStart: settings.dayStart(of: day))
        let done = plan.due.filter { histories[$0]?.progress(on: day).isComplete == true }.count
        if plan.due.isEmpty {
            return Text(day == today ? "Nothing due today." : "Nothing was due.")
        } else if done == plan.due.count {
            return Text(day == today ? "Every habit done today. Well done!" : "Every habit done.")
        } else {
            return Text("\(done) of \(plan.due.count) done")
        }
    }
}

/// The line that starts each day in the Day view timeline (DV-06): a small date and a hairline.
struct DayDivider: View {
    let day: LocalDay
    let today: LocalDay

    var body: some View {
        HStack(spacing: 8) {
            Text(day == today ? String(localized: "Today") : Wording.dayTitle(day))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.habitiSecondary)
                .fixedSize()
            Rectangle()
                .fill(.separator)
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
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
    @Binding var expanded: Set<Int>
    let openLog: (Habit, WallClockTime?, Bool) -> Void
    let delete: (Habit) -> Void
    @Binding var nowVisible: Bool
    let nowMoved: (CGFloat) -> Void

    @Environment(AppSettings.self) private var settings
    @State private var showNotDue = false

    var body: some View {
        let items = TimelineLayout.layout(
            times: plan.timed.map(\.time),
            dayStart: settings.dayStart(of: day),
            now: now,
            expanded: expanded
        )
        VStack(alignment: .leading, spacing: 8) {
            if now != nil && !items.contains(where: Self.holdsNow) {
                nowMarker
            }

            if !plan.anyTime.isEmpty {
                Text("Any time")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.habitiSecondary)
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
                        .foregroundStyle(Color.habitiSecondary)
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
        case .quiet(_, _, let containsNow): return containsNow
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
                openLog: { slot, focusNote in openLog(habit, slot, focusNote) },
                delete: { delete(habit) }
            )
        }
    }

    @ViewBuilder
    private func timelineItem(_ item: TimelineItem) -> some View {
        switch item {
        case .group(let time):
            HStack(alignment: .top, spacing: 8) {
                Text(time.formatted)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.habitiSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 56, alignment: .leading)
                    .padding(.top, 18)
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
        case .quiet(let key, let hours, let containsNow):
            Button {
                withAnimation(.snappy) { _ = expanded.insert(key) }
            } label: {
                HStack(spacing: 8) {
                    Color.clear.frame(width: 56)
                    VStack(alignment: .leading, spacing: 6) {
                        DottedLine()
                        if containsNow, let now {
                            NowLine(time: now)
                        }
                        Text("\(hours) quiet hours")
                            .font(.caption)
                            .foregroundStyle(Color.habitiSecondary)
                        DottedLine()
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(hours) quiet hours"))
            .accessibilityHint(Text("Shows these hours in full."))
            .background {
                if containsNow { nowAnchor }
            }
        case .now(let time):
            NowLine(time: time)
                .padding(.vertical, 6)
                .background { nowAnchor }
        }
    }

    /// Where Day view scrolls to for "now" (LCH-03, DV-07).
    private var nowAnchor: some View {
        Color.clear
            .id(DayView.nowID)
            .onScrollVisibilityChange(threshold: 0.1) { visible in
                nowVisible = visible
            }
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

/// The current time: a thin accent-coloured line with the time beside it (DV-03).
struct NowLine: View {
    let time: WallClockTime

    var body: some View {
        HStack(spacing: 6) {
            Text(time.formatted)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.habitiAccent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 56, alignment: .leading)
            Capsule()
                .fill(Color.habitiAccent)
                .frame(height: 2)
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
