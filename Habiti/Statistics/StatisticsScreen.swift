import HabitiCore
import SwiftData
import SwiftUI

/// The summary cards on Statistics (design section 4.6). The raw value names the card in the saved
/// layout, so it must not change.
enum SummaryCard: String, CaseIterable, Identifiable {
    case completion, completed, partial, failed, perfectDays, perfectStreak, partialStreak
    case activeHabits, change, mostConsistent, needsAttention, timeOfDay, milestones

    var id: String { rawValue }

    static let all = allCases.map(\.rawValue)

    var title: String {
        switch self {
        case .completion: return String(localized: "Completion")
        case .completed: return String(localized: "Completed")
        case .partial: return String(localized: "Partial")
        case .failed: return String(localized: "Failed")
        case .perfectDays: return String(localized: "Perfect days")
        case .perfectStreak: return String(localized: "Perfect streaks")
        case .partialStreak: return String(localized: "Partial streaks")
        case .activeHabits: return String(localized: "Active habits")
        case .change: return String(localized: "Change vs previous period")
        case .mostConsistent: return String(localized: "Most consistent")
        case .needsAttention: return String(localized: "Needs attention")
        case .timeOfDay: return String(localized: "Time of day")
        case .milestones: return String(localized: "Milestones")
        }
    }
}

/// Statistics (spec 4.13): a timeframe menu, summary tiles in two columns, and a card for each active
/// habit. Edit switches to the list of cards (4.14).
struct StatisticsScreen: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    @State private var summary: StatisticsSummary?
    @State private var showCustomRange = false

    /// The numbers are worked out again when any of these change.
    private struct Inputs: Equatable {
        let revision: Int
        let timeframe: StatisticsTimeframe
        let today: LocalDay
    }

    var body: some View {
        @Bindable var shell = shell
        TimelineView(.everyMinute) { context in
            let today = settings.clock.habitDay(containing: context.date)
            NavigationStack(path: $shell.statisticsPath) {
                Group {
                    if shell.editingStatistics {
                        StatisticsEditor(showCustomRange: $showCustomRange)
                    } else {
                        dashboard
                    }
                }
                .clearsTabBar()
                .navigationDestination(for: HabitRoute.self) { route in
                    HabitDetailScreen(habitID: route.habitID)
                }
            }
            .task(id: Inputs(revision: store.revision, timeframe: settings.timeframe, today: today)) {
                await update(today: today)
            }
        }
        .sheet(isPresented: $showCustomRange) { CustomRangeSheet().environment(\.isOverWallpaper, false) }
    }

    /// Works the numbers out away from the main thread, so years of history never hold up a swipe.
    private func update(today: LocalDay) async {
        let tracked = store.trackedHabits()
        let timeframe = settings.timeframe
        let clock = settings.clock
        let task = Task.detached(priority: .userInitiated) {
            Statistics.summary(habits: tracked, timeframe: timeframe, today: today, clock: clock)
        }
        let result = await task.value
        guard !Task.isCancelled else { return }
        summary = result
    }

    @ViewBuilder
    private var dashboard: some View {
        Group {
            if habits.isEmpty {
                ContentUnavailableView(
                    "No statistics yet",
                    systemImage: "chart.bar",
                    description: Text("Add a habit, and your streaks and completion appear here.")
                )
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        TimeframeMenu(showCustomRange: $showCustomRange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let summary {
                            tiles(summary)
                            habitCards(summary)
                        } else {
                            ProgressView().padding(.top, 60)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .accessibilityIdentifier("statistics.scroll")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .habitiBackground(.main, grouped: true)
        .safeAreaBar(edge: .top) {
            ScreenHeading(title: String(localized: "Statistics"), identifier: "statistics.header") {
                if !habits.isEmpty {
                    Button("Edit") { withAnimation(.snappy) { shell.editingStatistics = true } }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("statistics.edit")
                }
            }
        }
        .navigationTitle("Statistics")
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    // MARK: Summary tiles (STA-02)

    private func tiles(_ summary: StatisticsSummary) -> some View {
        let cards = settings.summaryCards.visible(SummaryCard.all).compactMap(SummaryCard.init(rawValue:))
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(cards) { card in
                tile(card, summary)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("tile.\(card.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func tile(_ card: SummaryCard, _ summary: StatisticsSummary) -> some View {
        switch card {
        case .completion:
            StatTile(title: card.title, value: summary.counts.completion.map(Wording.percent) ?? "–")
        case .completed:
            StatTile(title: card.title, value: summary.counts.complete.formatted())
        case .partial:
            StatTile(title: card.title, value: summary.counts.partial.formatted())
        case .failed:
            StatTile(title: card.title, value: summary.counts.failed.formatted())
        case .perfectDays:
            StatTile(title: card.title, value: summary.perfectDays.formatted())
        case .perfectStreak:
            StatTile(
                title: card.title,
                value: Wording.streak(summary.overall.currentPerfect, unit: .days),
                detail: String(localized: "Best \(summary.overall.bestPerfect.formatted())")
            )
        case .partialStreak:
            StatTile(
                title: card.title,
                value: Wording.streak(summary.overall.currentPartial, unit: .days),
                detail: String(localized: "Best \(summary.overall.bestPartial.formatted())")
            )
        case .activeHabits:
            StatTile(title: card.title, value: summary.activeHabits.formatted())
        case .change:
            StatTile(title: card.title, value: change(summary.change))
        case .mostConsistent:
            StatTile(title: card.title, text: mostConsistent(summary))
        case .needsAttention:
            StatTile(title: card.title, text: needsAttention(summary))
        case .timeOfDay:
            timeOfDayTile(summary)
        case .milestones:
            StatTile(title: card.title, value: summary.milestonesReached.formatted())
        }
    }

    /// STA-03: "▲ 6 points".
    private func change(_ change: Double?) -> String {
        guard let change else { return "–" }
        let points = Int((change * 100).rounded())
        if points == 0 { return String(localized: "No change") }
        let arrow = points > 0 ? "▲" : "▼"
        return arrow + " " + String(localized: "\(abs(points)) points")
    }

    private func name(_ id: UUID) -> String? {
        habits.first { $0.id == id }?.name
    }

    private func mostConsistent(_ summary: StatisticsSummary) -> String {
        if let id = summary.mostConsistent, let name = name(id) { return name }
        return summary.weeksNeeded > 0 ? Wording.weeksNeeded(summary.weeksNeeded) : "–"
    }

    private func needsAttention(_ summary: StatisticsSummary) -> String {
        if summary.weeksNeeded > 0 { return Wording.weeksNeeded(summary.weeksNeeded) }
        let names = summary.needsAttention.compactMap { name($0) }
        return names.isEmpty ? String(localized: "Nothing. All going well.") : names.formatted(.list(type: .and))
    }

    @ViewBuilder
    private func timeOfDayTile(_ summary: StatisticsSummary) -> some View {
        let total = summary.timeOfDay.values.reduce(0, +)
        if summary.weeksNeeded > 0 {
            StatTile(title: SummaryCard.timeOfDay.title, text: Wording.weeksNeeded(summary.weeksNeeded))
        } else if total == 0 {
            StatTile(title: SummaryCard.timeOfDay.title, value: "–")
        } else {
            StatCard {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(TimeOfDay.allCases, id: \.self) { time in
                        let share = Double(summary.timeOfDay[time] ?? 0) / Double(total)
                        HStack(spacing: 6) {
                            Text(Wording.timeOfDay(time)).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            Text(Wording.percent(share)).font(.caption2.weight(.semibold).monospacedDigit())
                        }
                    }
                    Spacer(minLength: 0)
                    Text(SummaryCard.timeOfDay.title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Habit cards

    private func habitCards(_ summary: StatisticsSummary) -> some View {
        let byID = Dictionary(summary.habits.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let visible = settings.habitCards.visible(summary.habits.map(\.id.uuidString))
        return VStack(spacing: 12) {
            ForEach(visible, id: \.self) { key in
                if let statistics = byID[key], let habit = habits.first(where: { $0.id == statistics.id }) {
                    HabitStatCard(habit: habit, statistics: statistics) {
                        shell.statisticsPath = [HabitRoute(habitID: habit.id)]
                    }
                }
            }
        }
    }
}

/// A card's background: solid, or frosted over the wallpaper (spec 4.18).
struct StatCard<Content: View>: View {
    var minHeight: CGFloat = 92
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: minHeight - 28, alignment: .topLeading)
            .padding(14)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(Color.habitiCard, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

/// A compact tile: a big value with its name below (STA-02).
struct StatTile: View {
    let title: String
    var value: String?
    /// Longer text, such as a habit's name, in a smaller size than a number.
    var text: String?
    var detail: String?

    var body: some View {
        StatCard {
            VStack(alignment: .leading, spacing: 4) {
                if let value {
                    Text(value)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.habitiAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if let text {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.habitiAccent)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let detail {
                    Text(detail)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// One habit: its name, completion bar and current perfect streak (STA-02).
private struct HabitStatCard: View {
    let habit: Habit
    let statistics: HabitStatistics
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            StatCard(minHeight: 72) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        HabitIconView(icon: habit.icon, size: 18)
                        Text(habit.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Wording.streak(statistics.streaks.currentPerfect, unit: statistics.streakUnit))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 10) {
                        CompletionBar(share: statistics.counts.completion ?? 0)
                        Text(statistics.counts.completion.map(Wording.percent) ?? "–")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("card.\(habit.name)")
    }
}

struct CompletionBar: View {
    let share: Double

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(Color(.tertiarySystemFill))
            Capsule()
                .fill(Color.habitiAccent)
                .frame(width: geometry.size.width * min(max(share, 0), 1))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Timeframe (STA-01)

private let fixedTimeframes: [StatisticsTimeframe] = [.last7Days, .last30Days, .last90Days, .thisYear, .allTime]

private struct TimeframeMenu: View {
    @Environment(AppSettings.self) private var settings
    @Binding var showCustomRange: Bool

    var body: some View {
        Menu {
            ForEach(fixedTimeframes, id: \.self) { timeframe in
                Button {
                    settings.timeframe = timeframe
                } label: {
                    if settings.timeframe == timeframe {
                        Label(Wording.timeframe(timeframe), systemImage: "checkmark")
                    } else {
                        Text(Wording.timeframe(timeframe))
                    }
                }
            }
            Button("Custom range…", systemImage: "calendar") { showCustomRange = true }
        } label: {
            Label(Wording.timeframe(settings.timeframe), systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier("statistics.timeframe")
    }
}

/// Two date pickers for a custom range.
private struct CustomRangeSheet: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var from = LocalDay(date: .now).adding(days: -29).date
    @State private var to = Date.now

    var body: some View {
        NavigationStack {
            HabitiForm {
                Section {
                    DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                    DatePicker("To", selection: $to, in: from...Date.now, displayedComponents: .date)
                }
            }
            .navigationTitle("Custom range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        settings.timeframe = .custom(from: LocalDay(date: from), to: LocalDay(date: to))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if case .custom(let first, let last) = settings.timeframe {
                from = first.date
                to = min(last.date, .now)
            }
        }
    }
}

// MARK: - Edit mode (spec 4.14)

/// The list of cards in edit mode: − hides, + shows, ≡ drags (SED-01, SED-02).
private struct StatisticsEditor: View {
    @Binding var showCustomRange: Bool

    @Environment(AppSettings.self) private var settings
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @State private var confirmReset = false

    var body: some View {
        let active = habits.filter(\.isActive)
        let habitKeys = active.map(\.id.uuidString)
        HabitiForm(level: .main) {
            Section {
                ForEach(settings.summaryCards.arranged(SummaryCard.all), id: \.self) { key in
                    row(
                        title: SummaryCard(rawValue: key)?.title ?? key,
                        icon: nil,
                        hidden: settings.summaryCards.isHidden(key),
                        id: key
                    ) {
                        settings.summaryCards.setHidden(key, !settings.summaryCards.isHidden(key), available: SummaryCard.all)
                    }
                }
                .onMove { from, to in
                    var cards = settings.summaryCards.arranged(SummaryCard.all)
                    cards.move(fromOffsets: from, toOffset: to)
                    settings.summaryCards.reorder(cards)
                }
            } header: {
                Text("Summary")
            } footer: {
                Text("Drag ≡ to reorder. Hidden cards move to the bottom.")
            }

            if !active.isEmpty {
                Section("Habit cards") {
                    ForEach(settings.habitCards.arranged(habitKeys), id: \.self) { key in
                        if let habit = active.first(where: { $0.id.uuidString == key }) {
                            row(title: habit.name, icon: habit.icon, hidden: settings.habitCards.isHidden(key), id: habit.name) {
                                settings.habitCards.setHidden(key, !settings.habitCards.isHidden(key), available: habitKeys)
                            }
                        }
                    }
                    .onMove { from, to in
                        var cards = settings.habitCards.arranged(habitKeys)
                        cards.move(fromOffsets: from, toOffset: to)
                        settings.habitCards.reorder(cards)
                    }
                }
            }

            Section {
                ForEach(fixedTimeframes, id: \.self) { timeframe in
                    timeframeRow(Wording.timeframe(timeframe), selected: settings.timeframe == timeframe) {
                        settings.timeframe = timeframe
                    }
                }
                timeframeRow(String(localized: "Custom range…"), selected: !fixedTimeframes.contains(settings.timeframe)) {
                    showCustomRange = true
                }
            } header: {
                Text("Timeframe")
            } footer: {
                Text("The timeframe is also a menu at the top of Statistics.")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Edit cards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Reset") { confirmReset = true }
                    .confirmationDialog("Reset the cards?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button("Reset", role: .destructive) {
                            withAnimation(.snappy) {
                                settings.summaryCards = CardLayout()
                                settings.habitCards = CardLayout()
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Every card is shown again, in the original order.")
                    }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { withAnimation(.snappy) { shell.editingStatistics = false } }
                    .accessibilityIdentifier("statistics.done")
            }
        }
    }

    private func row(title: String, icon: String?, hidden: Bool, id: String, toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { toggle() }
            } label: {
                Image(systemName: hidden ? "plus.circle.fill" : "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, hidden ? Color.green : Color.red)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(hidden ? "Show \(title)" : "Hide \(title)"))
            .accessibilityIdentifier("toggle.\(id)")
            if let icon {
                HabitIconView(icon: icon, size: 16)
            }
            Text(title)
                .foregroundStyle(hidden ? .secondary : .primary)
        }
    }

    private func timeframeRow(_ title: String, selected: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.habitiAccent)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
