import Charts
import HabitiCore
import SwiftUI

/// Habit detail (spec 4.15), from a Statistics card or Details in the long-press menu.
struct HabitDetailScreen: View {
    let habitID: UUID

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @State private var statistics: HabitStatistics?
    @State private var allRuns = false

    private struct Inputs: Equatable {
        let revision: Int
        let timeframe: StatisticsTimeframe
        let today: LocalDay
    }

    private static let notesShown = 50
    private static let runsShown = 6

    var body: some View {
        let _ = store.revision
        let today = settings.today
        Group {
            if let habit = store.habit(id: habitID) {
                content(habit, today: today)
            } else {
                ContentUnavailableView("This habit was deleted.", systemImage: "trash")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clearsTabBar()
        .habitiBackground(.page, grouped: true)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Inputs(revision: store.revision, timeframe: settings.timeframe, today: today)) {
            await update(today: today)
        }
    }

    private func update(today: LocalDay) async {
        guard let habit = store.trackedHabits().first(where: { $0.id == habitID }) else { return }
        let timeframe = settings.timeframe
        let clock = settings.clock
        let task = Task.detached(priority: .userInitiated) {
            Statistics.habit(habit, range: timeframe.range(today: today, firstDay: habit.history.rules.start), today: today, clock: clock)
        }
        let result = await task.value
        guard !Task.isCancelled else { return }
        statistics = result
    }

    private func content(_ habit: Habit, today: LocalDay) -> some View {
        let history = store.history(of: habit)
        let version = history.rules.currentVersion(today: today)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(habit, version: version)
                if let statistics {
                    streakTiles(statistics)
                }
                HabitMonths(habit: TrackedHabit(id: habit.id, sortOrder: 0, history: history, isActive: habit.isActive, archivedOn: habit.archivedOn), today: today)
                if let statistics {
                    metrics(statistics, version: version)
                    if !version.frequency.isQuota {
                        weekdays(statistics)
                    }
                    trend(statistics)
                    streakHistory(statistics)
                }
                notes(habit)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("detail.scroll")
        .navigationTitle(habit.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { shell.editor = .edit(habit) }
                    .accessibilityIdentifier("detail.edit")
            }
        }
    }

    // MARK: Header and streaks (HD-01, HD-02)

    private func header(_ habit: Habit, version: HabitVersion) -> some View {
        HStack(spacing: 14) {
            HabitIconView(icon: habit.icon, size: 26)
                .frame(width: 56, height: 56)
                .background(Color.habitiAccent.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name)
                    .font(.title2.weight(.bold))
                Text(Wording.summary(version) + " · " + tracking(version))
                    .font(.subheadline)
                    .foregroundStyle(Color.habitiSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tracking(_ version: HabitVersion) -> String {
        guard let measure = version.tracking.measure else { return String(localized: "simple") }
        return Wording.amount(measure.target) + " " + measure.unit(for: measure.target)
    }

    private func streakTiles(_ statistics: HabitStatistics) -> some View {
        HStack(spacing: 12) {
            StatTile(
                title: String(localized: "Perfect streak"),
                value: Wording.streak(statistics.streaks.currentPerfect, unit: statistics.streakUnit),
                detail: String(localized: "Best \(statistics.streaks.bestPerfect.formatted())")
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("detail.perfect")
            StatTile(
                title: String(localized: "Partial streak"),
                value: Wording.streak(statistics.streaks.currentPartial, unit: statistics.streakUnit),
                detail: String(localized: "Best \(statistics.streaks.bestPartial.formatted())")
            )
            .accessibilityElement(children: .combine)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Metrics (HD-04)

    private func metrics(_ statistics: HabitStatistics, version: HabitVersion) -> some View {
        section(Wording.timeframe(settings.timeframe)) {
            VStack(spacing: 0) {
                metric("Completion", statistics.counts.completion.map(Wording.percent))
                metric("Completed", statistics.counts.complete.formatted())
                metric("Partial", statistics.counts.partial.formatted())
                metric("Failed", statistics.counts.failed.formatted())
                if let measure = version.tracking.measure {
                    metric("Average amount", statistics.averageAmount.map { Wording.amount($0) + " " + measure.unit(for: $0) })
                }
                if !version.isAnyTime {
                    metric("On-time rate", statistics.onTimeRate.map(Wording.percent))
                }
                metric("Longest gap", Wording.streak(statistics.longestGap, unit: statistics.streakUnit), last: statistics.weeksNeeded == 0 && version.frequency.isQuota)
                if statistics.weeksNeeded > 0 {
                    Text(Wording.weeksNeeded(statistics.weeksNeeded))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("detail.weeksNeeded")
                } else if !version.frequency.isQuota {
                    metric("Best day", pattern(statistics.bestWeekday, name: Self.weekday))
                    metric("Worst day", pattern(statistics.worstWeekday, name: Self.weekday))
                    metric("Best week of the month", pattern(statistics.bestWeekOfMonth, name: Wording.weekOfMonth))
                    metric("Worst week of the month", pattern(statistics.worstWeekOfMonth, name: Wording.weekOfMonth))
                    metric("Best month", pattern(statistics.bestMonth, name: Wording.monthName))
                    metric("Worst month", pattern(statistics.worstMonth, name: Wording.monthName), last: true)
                }
            }
            .padding(.horizontal, 14)
            .background(Color.habitiCard, in: .rect(cornerRadius: 18, style: .continuous))
        }
    }

    private nonisolated static func weekday(_ key: Int) -> String {
        Weekday(rawValue: key).map(Wording.weekdayName) ?? ""
    }

    private func pattern(_ extreme: PatternExtreme?, name: (Int) -> String) -> String? {
        extreme.map { name($0.key) + " (" + Wording.percent($0.completion) + ")" }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String?, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                Spacer(minLength: 12)
                Text(value ?? "–")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 11)
            if !last { Divider() }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Completion by weekday and trend

    private func weekdays(_ statistics: HabitStatistics) -> some View {
        let worst = statistics.weeksNeeded == 0 ? statistics.worstWeekday : nil
        return section(String(localized: "Completion by weekday")) {
            StatCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(Wording.orderedWeekdays, id: \.self) { weekday in
                            let share = statistics.byWeekday[weekday.rawValue]?.completion
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(share == nil ? Color(.tertiarySystemFill) : Color.habitiAccent.opacity(worst?.key == weekday.rawValue ? 1 : 0.55))
                                    .frame(height: max(4, 110 * (share ?? 0)))
                                    .frame(height: 110, alignment: .bottom)
                                Text(Wording.weekdayLetter(weekday))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(Wording.weekdayName(weekday) + ", " + (share.map(Wording.percent) ?? "–")))
                        }
                    }
                    if statistics.weeksNeeded > 0 {
                        Text(Wording.weeksNeeded(statistics.weeksNeeded))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let worst {
                        Text("Worst day: \(Self.weekday(worst.key)) (\(Wording.percent(worst.completion)))")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.habitiAccent)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func trend(_ statistics: HabitStatistics) -> some View {
        if statistics.weekly.count >= 2 {
            section(String(localized: "Weekly completion")) {
                StatCard {
                    Chart(statistics.weekly, id: \.week) { point in
                        LineMark(x: .value("Week", point.week.date), y: .value("Completion", point.completion))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Color.habitiAccent)
                    }
                    .chartYScale(domain: 0...1)
                    .chartYAxis {
                        AxisMarks(values: [0, 0.5, 1]) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let share = value.as(Double.self) { Text(Wording.percent(share)) }
                            }
                        }
                    }
                    .frame(height: 140)
                }
            }
        }
    }

    // MARK: Streak history and milestones

    private func streakHistory(_ statistics: HabitStatistics) -> some View {
        let runs = Array(statistics.runs.reversed())
        let longest = runs.map(\.length).max() ?? 1
        let shown = allRuns ? runs : Array(runs.prefix(Self.runsShown))
        return section(String(localized: "Streak history")) {
            StatCard(minHeight: 60) {
                VStack(alignment: .leading, spacing: 12) {
                    if runs.isEmpty {
                        Text("No perfect streaks yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(shown, id: \.first) { run in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(run.first == run.last ? Wording.shortDate(run.first) : Wording.longRange(run.first, run.last))
                                Spacer(minLength: 8)
                                Text(Wording.streak(run.length, unit: statistics.streakUnit))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .font(.footnote)
                            CompletionBar(share: Double(run.length) / Double(longest))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if runs.count > Self.runsShown {
                        Button(allRuns ? "Show less" : "Show all") {
                            withAnimation(.snappy) { allRuns.toggle() }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    Divider()
                    let reached = statistics.milestones
                    Text(reached.isEmpty
                         ? String(localized: "Milestones: none yet")
                         : String(localized: "Milestones: \(reached.map { $0.formatted() }.formatted(.list(type: .and)))"))
                        .font(.footnote.weight(.medium))
                        .accessibilityIdentifier("detail.milestones")
                }
            }
        }
    }

    // MARK: Notes

    @ViewBuilder
    private func notes(_ habit: Habit) -> some View {
        let noted = (habit.logs ?? [])
            .filter { !$0.note.isEmpty }
            .sorted { ($0.day, $0.loggedAt) > ($1.day, $1.loggedAt) }
        if !noted.isEmpty {
            section(String(localized: "Notes")) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(noted.prefix(Self.notesShown)) { log in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Wording.shortDate(LocalDay(number: log.day)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(log.note)
                                .font(.subheadline)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                        if log.id != noted.prefix(Self.notesShown).last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 14)
                .background(Color.habitiCard, in: .rect(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.habitiSecondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

/// The habit's months, scrolling sideways, newest last (HD-03). Tapping a day opens it in Day view
/// (HD-05).
private struct HabitMonths: View {
    let habit: TrackedHabit
    let today: LocalDay
    @Environment(ShellState.self) private var shell
    /// The month in view. Opens on the newest.
    @State private var shown: CalendarMonth.ID?

    init(habit: TrackedHabit, today: LocalDay) {
        self.habit = habit
        self.today = today
        _shown = State(initialValue: CalendarMonth(today).id)
    }

    private static let cellHeight: CGFloat = 30
    private static let spacing: CGFloat = 5

    var body: some View {
        let first = min(habit.history.rules.start, today)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(CalendarMonth.months(from: first, through: today)) { month in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(month.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.habitiSecondary)
                            .accessibilityAddTraits(.isHeader)
                        WeekdayLetters(spacing: Self.spacing)
                        MonthGrid(month: month, spacing: Self.spacing) { day in
                            cell(day)
                        }
                    }
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        // Tall enough for a month of six weeks.
        .frame(height: 6 * (Self.cellHeight + Self.spacing) + 46)
        // The room for the tab bar belongs to the page, not to this row of months.
        .contentMargins(.bottom, 0)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $shown, anchor: .trailing)
    }

    private func cell(_ day: LocalDay) -> some View {
        let state = habit.cell(on: day, today: today)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return shape
            .fill(day > today ? Color.clear : HeatMapColour.fill(state))
            .frame(height: Self.cellHeight)
            .overlay {
                if day == today {
                    shape.strokeBorder(Color.primary, lineWidth: 2)
                } else if day > today {
                    shape.strokeBorder(Color(.separator), lineWidth: 0.5)
                }
            }
            .contentShape(.rect)
            .onTapGesture {
                if day <= today { shell.openDay(day) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(Wording.dayTitle(day) + ", " + Self.name(state)))
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(day > today)
    }

    private static func name(_ cell: HabitDayCell) -> String {
        switch cell {
        case .notDue: return String(localized: "Not due")
        case .failed: return String(localized: "Not done")
        case .partial: return String(localized: "Partial")
        case .complete: return String(localized: "Done")
        case .open: return String(localized: "Still open")
        }
    }
}
