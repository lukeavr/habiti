import HabitiCore
import SwiftData
import SwiftUI

/// A week, month or year in one of the Habits views.
struct OverviewPeriod: Equatable {
    let view: HabitsPeriod
    /// The week's first day, the month's `CalendarMonth.id`, or the year.
    let id: Int

    /// The period that holds `day`.
    init(_ view: HabitsPeriod, containing day: LocalDay) {
        self.view = view
        switch view {
        case .week: id = WeekStart.fixed(HabitCalendar.weekStart).startOfWeek(containing: day).number
        case .month: id = CalendarMonth(day).id
        case .day, .year: id = day.year
        }
    }

    init(_ view: HabitsPeriod, id: Int) {
        self.view = view
        self.id = id
    }

    var days: ClosedRange<LocalDay> {
        switch view {
        case .week:
            let start = LocalDay(number: id)
            return start...start.adding(days: 6)
        case .month:
            let month = CalendarMonth(id: id)
            return month.first...month.last
        case .day, .year:
            return LocalDay(year: id, month: 1, day: 1)!...LocalDay(year: id, month: 12, day: 31)!
        }
    }

    /// "Week 52", "December 2026" or "2026" (NAV-08). A week of another year than this one names it.
    func title(today: LocalDay) -> String {
        switch view {
        case .week:
            let start = WeekStart.fixed(HabitCalendar.weekStart)
            let (week, year) = start.weekNumber(containing: LocalDay(number: id))
            return year == start.weekNumber(containing: today).year
                ? String(localized: "Week \(String(week))")
                : String(localized: "Week \(String(week)), \(String(year))")
        case .month: return CalendarMonth(id: id).title
        case .day, .year: return String(id)
        }
    }
}

/// The heading on Habits, which names the day, week, month or year in view, and the line under it
/// (NAV-08, DV-01).
struct HabitsHeading: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = settings.clock.habitDay(containing: context.date)
            if shell.period == .day {
                let day = min(shell.dayInView ?? today, today)
                ScreenHeading(
                    title: Wording.dayHeading(day),
                    spoken: Wording.dayTitle(day),
                    identifier: day == today ? "day.header.today" : "day.header",
                    summary: daySummary(day, today: today)
                )
            } else {
                let period = inView(today: today)
                ScreenHeading(title: period.title(today: today), identifier: "overview.header", summary: perfectDays(period, today: today))
            }
        }
    }

    private func inView(today: LocalDay) -> OverviewPeriod {
        // Until the list says what is in view, it is the newest period, where every view starts.
        guard let period = shell.overviewInView, period.view == shell.period else {
            return OverviewPeriod(shell.period, containing: today)
        }
        return period
    }

    /// "3 of 6 done". It counts due habits only (PRF-01).
    private func daySummary(_ day: LocalDay, today: LocalDay) -> String {
        guard habits.contains(where: \.isActive) else { return "" }
        let histories = store.histories(of: habits)
        let planned = habits.map { $0.planned(from: histories[$0.id]!) }
        let plan = DayPlanner.plan(day: day, today: today, habits: planned, dayStart: settings.dayStart(of: day))
        let done = plan.due.count { histories[$0]?.progress(on: day).isComplete == true }
        if plan.due.isEmpty {
            return day == today ? String(localized: "Nothing due today.") : String(localized: "Nothing was due.")
        } else if done == plan.due.count {
            return day == today ? String(localized: "Every habit done today. Well done!") : String(localized: "Every habit done.")
        }
        return String(localized: "\(done) of \(plan.due.count) done")
    }

    /// "11 perfect days" (HM6).
    private func perfectDays(_ period: OverviewPeriod, today: LocalDay) -> String {
        guard !habits.isEmpty else { return "" }
        let days = period.days
        guard days.lowerBound <= today else { return "" }
        let count = (0...days.lowerBound.days(until: min(days.upperBound, today))).count {
            store.overview(of: days.lowerBound.adding(days: $0), today: today).isPerfect
        }
        return String(localized: "\(count) perfect days")
    }
}
