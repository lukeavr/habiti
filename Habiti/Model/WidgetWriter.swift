import Foundation
import HabitiCore
import SwiftUI
import WidgetKit

/// Keeps what the widgets show up to date (WID-01).
@MainActor
final class WidgetWriter {
    private weak var store: HabitStore?
    private weak var appearance: Appearance?
    private var task: Task<Void, Never>?
    private var last: WidgetSnapshot?

    init(store: HabitStore, appearance: Appearance) {
        self.store = store
        self.appearance = appearance
    }

    /// Updates the widgets soon. Calls close together are merged.
    func refresh() {
        guard AppGroup.folder != nil else { return }
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.update()
        }
    }

    /// Updates the widgets now, and waits until they have the new content.
    func update() async {
        guard let folder = AppGroup.folder, let snapshot = await snapshot(), snapshot != last else { return }
        do {
            try snapshot.write(to: folder)
            last = snapshot
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // The widgets keep what they show, and the next change tries again.
        }
    }

    /// Works out what the widgets show: today and the next two days, the streaks, and the scores of this and
    /// last year.
    func snapshot(at date: Date = .now) async -> WidgetSnapshot? {
        guard let store, let appearance else { return nil }
        let clock = store.settings.clock
        let today = clock.habitDay(containing: date)
        let habits = store.allHabits()
        let histories = store.histories(of: habits)
        let days = (0...2).map { day(today.adding(days: $0), today: today, habits: habits, histories: histories, clock: clock) }

        let tracked = store.trackedHabits()
        let start = max(LocalDay(year: today.year, month: 1, day: 1)!, Overviews.firstDay(of: tracked) ?? today)
        // The week in view can start in the year before.
        let first = min(start, WeekStart.fixed(HabitCalendar.weekStart).startOfWeek(containing: today))
        let (scores, overall) = await Task.detached(priority: .utility) {
            let scores = (0...first.days(until: today)).map {
                WidgetSnapshot.Score(score: Overviews.overview(of: first.adding(days: $0), today: today, habits: tracked).score)
            }
            return (scores, Statistics.summary(habits: tracked, timeframe: .allTime, today: today, clock: clock).overall)
        }.value

        var streaks = [WidgetSnapshot.Streak(
            habitID: nil, name: String(localized: "Overall"), icon: "sf:flame.fill", perfect: overall.currentPerfect,
            perfectText: Wording.streak(overall.currentPerfect, unit: .days), partialText: Wording.streak(overall.currentPartial, unit: .days)
        )]
        for habit in habits where habit.isActive {
            guard let history = histories[habit.id] else { continue }
            let streak = history.streaks(today: today)
            let unit = history.streakUnit(today: today)
            streaks.append(WidgetSnapshot.Streak(
                habitID: habit.id, name: habit.name, icon: habit.icon, perfect: streak.currentPerfect,
                perfectText: Wording.streak(streak.currentPerfect, unit: unit), partialText: Wording.streak(streak.currentPartial, unit: unit)
            ))
        }
        let accent = appearance.accentUIColor
        return WidgetSnapshot(
            days: days, streaks: streaks, scoresStart: first, scores: scores, weekStart: HabitCalendar.weekStart,
            accentLight: RGBColor(accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))),
            accentDark: RGBColor(accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)))
        )
    }

    private func day(_ day: LocalDay, today: LocalDay, habits: [Habit], histories: [UUID: HabitHistory], clock: DayClock) -> WidgetSnapshot.Day {
        let byID = Dictionary(habits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let dayStart = store?.settings.dayStart(of: day) ?? .midnight
        let plan = DayPlanner.plan(day: day, today: today, habits: habits.map { $0.planned(from: histories[$0.id]!) }, dayStart: dayStart)
        func row(_ id: UUID, _ slot: WallClockTime?) -> WidgetSnapshot.Row? {
            guard let habit = byID[id], let history = histories[id] else { return nil }
            let version = history.rules.version(on: day)
            let progress = history.progress(on: day)
            let measure = version.tracking.measure
            let quota = history.quotaProgress(containing: day)
            let done = measure == nil && quota == nil ? progress.isDone(slot: slot) || progress.isComplete : quota?.isMet ?? progress.isComplete
            let fraction = quota.map { min(Double($0.doneCount) / Double(max($0.times, 1)), 1) }
                ?? (measure == nil ? (done ? 1 : 0) : progress.fraction(measure: measure))
            // CT6: a measured habit opens the app, unless its tap adds an amount.
            let logs = measure == nil || habit.tapBehaviour == .addAmount
            return WidgetSnapshot.Row(
                habitID: id, name: habit.name, icon: habit.icon, slotMinutes: slot?.minutesSinceMidnight, isDone: done, fraction: fraction,
                detail: measure.map { Wording.progress(total: progress.total, measure: $0) } ?? quota.map(Wording.quota),
                tap: logs ? .logs : .opensLog
            )
        }
        let rows = plan.anyTime.compactMap { row($0, nil) } + plan.timed.flatMap { group in group.habitIDs.compactMap { row($0, group.time) } }
        return WidgetSnapshot.Day(
            day: day,
            startsAt: clock.instant(of: dayStart, on: day),
            doneCount: plan.due.count { histories[$0]?.progress(on: day).isComplete == true },
            dueCount: plan.due.count,
            rows: rows,
            refreshAt: plan.timed.map { clock.instant(ofSlot: $0.time, onHabitDay: day) }
        )
    }
}

extension HabitStore {
    /// A tap on a circle in the Today widget: the same as a tap on the row in the app, except that a measured
    /// habit never opens the log screen here (WID-02, CT6).
    func tapFromWidget(habitID: UUID, day: LocalDay, slot: Int) {
        guard let habit = habit(id: habitID), habit.isActive else { return }
        let history = self.history(of: habit)
        let version = history.rules.version(on: day)
        guard !version.tracking.isMeasured || habit.tapBehaviour == .addAmount else { return }
        let slot = WallClockTime(minutes: slot)
        let command = RowCommands.command(
            for: .tap, version: version, progress: history.progress(on: day), slot: .some(version.slots.contains(slot) ? slot : nil),
            tap: habit.tapBehaviour == .addAmount ? .addAmount : .alwaysComplete, tapAmount: habit.tapAmount,
            swipe: .complete, canUndoCompletion: canUndoCompletion(of: habit, day: day)
        )
        perform(command, on: habit, day: day, slot: .some(slot), source: .widget)
    }
}
