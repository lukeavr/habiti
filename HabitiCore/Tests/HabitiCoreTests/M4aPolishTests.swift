import Foundation
import Testing
@testable import HabitiCore

// The Get Completion action (SC-04, SC-05) and the snapping of Day view (DV-16).

/// Wednesday.
private let today = d(2026, 12, 23)
private let clock = DayClock(timeZone: TimeZone(identifier: "UTC")!)

private func habit(_ frequency: Frequency = .everyDay, start: LocalDay, tracking: Tracking = .simple, done days: [LocalDay] = [], logs: [LogEntry] = []) -> TrackedHabit {
    let rules = HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: frequency, times: [], tracking: tracking)], pauses: [])
    let entries = days.map { LogEntry(day: $0, kind: .slotDone, loggedAt: utc($0.year, $0.month, $0.day, 9, 0)) }
    return TrackedHabit(id: UUID(), sortOrder: 0, history: HabitHistory(rules: rules, logs: entries + logs))
}

@Suite("Get Completion (SC-04, SC-05)")
struct CompletionTests {
    private func range(_ period: CompletionPeriod, on day: LocalDay = today, from weekday: Weekday = .monday, firstDay: LocalDay? = nil) -> ClosedRange<LocalDay>? {
        period.range(today: day, weekStart: .fixed(weekday), firstDay: firstDay)
    }

    @Test("Each period covers the right days, up to today")
    func periods() {
        #expect(range(.today) == today...today)
        #expect(range(.yesterday) == d(2026, 12, 22)...d(2026, 12, 22))
        #expect(range(.thisWeek) == d(2026, 12, 21)...today)
        #expect(range(.thisWeek, from: .sunday) == d(2026, 12, 20)...today)
        #expect(range(.lastWeek) == d(2026, 12, 14)...d(2026, 12, 20))
        #expect(range(.last7Days) == d(2026, 12, 17)...today)
        #expect(range(.thisMonth) == d(2026, 12, 1)...today)
        #expect(range(.lastMonth) == d(2026, 11, 1)...d(2026, 11, 30))
        #expect(range(.lastMonth, on: d(2027, 1, 5)) == d(2026, 12, 1)...d(2026, 12, 31))
        #expect(range(.last30Days) == d(2026, 11, 24)...today)
        #expect(range(.last90Days) == d(2026, 9, 25)...today)
        #expect(range(.thisYear) == d(2026, 1, 1)...today)
        #expect(range(.allTime, firstDay: d(2025, 3, 1)) == d(2025, 3, 1)...today)
    }

    @Test("Custom dates work either way round, stop at today, and can't all be in the future")
    func customDates() {
        #expect(range(.custom(from: d(2026, 12, 5), to: d(2026, 12, 1))) == d(2026, 12, 1)...d(2026, 12, 5))
        #expect(range(.custom(from: d(2026, 12, 20), to: d(2027, 1, 5))) == d(2026, 12, 20)...today)
        #expect(range(.custom(from: d(2026, 12, 24), to: d(2027, 1, 5))) == nil)
    }

    @Test("M4-42 today counts what is still open, like 3 of 6 done")
    func todayCountsOpenHabits() {
        let start = today.adding(days: -10)
        let habits = (0..<6).map { habit(start: start, done: $0 < 3 ? [today] : []) }
        let completion = Statistics.completion(of: habits, range: today...today, today: today)
        #expect(completion == Completion(completed: 3, due: 6))
        #expect(completion.percentage == 50)
    }

    @Test("M4-42 longer periods give the same number as Statistics")
    func matchesStatistics() {
        let start = today.adding(days: -200)
        let pages = Tracking.measured(Measure(unitSingular: "page", unitPlural: "pages", target: 20))
        var habits = [
            habit(start: start, done: (0...200).filter { $0 % 3 != 0 }.map { today.adding(days: -$0) }),
            habit(.quota(times: 3, per: .week), start: start, done: (0...200).filter { $0 % 4 == 0 }.map { today.adding(days: -$0) }),
            habit(start: start, tracking: pages, logs: (0...200).map { LogEntry(day: today.adding(days: -$0), kind: .amount, amount: $0 % 2 == 0 ? 20 : 10) }),
        ]
        habits.append(TrackedHabit(id: UUID(), sortOrder: 9, history: habits[0].history, isActive: false, archivedOn: today.adding(days: -5)))
        let pairs: [(CompletionPeriod, StatisticsTimeframe)] = [(.last7Days, .last7Days), (.last30Days, .last30Days), (.last90Days, .last90Days), (.thisYear, .thisYear), (.allTime, .allTime)]
        for (period, timeframe) in pairs {
            let summary = Statistics.summary(habits: habits, timeframe: timeframe, today: today, clock: clock)
            let days = period.range(today: today, weekStart: .fixed(.monday), firstDay: Overviews.firstDay(of: habits))!
            let completion = Statistics.completion(of: habits, range: days, today: today)
            #expect(completion.completed == summary.counts.complete)
            #expect(completion.due == summary.counts.total)
        }
        // M4-44: one habit on its own.
        let days = StatisticsTimeframe.last30Days.range(today: today, firstDay: nil)
        let alone = Statistics.habit(habits[2], range: days, today: today, clock: clock)
        #expect(Statistics.completion(of: [habits[2]], range: days, today: today).completed == alone.counts.complete)
    }

    @Test("M4-43 on its first day, this week counts like today")
    func firstDayOfTheWeek() {
        let monday = d(2026, 12, 21)
        let habits = [habit(start: d(2026, 12, 1), done: [monday]), habit(start: d(2026, 12, 1))]
        let days = CompletionPeriod.thisWeek.range(today: monday, weekStart: .fixed(.monday), firstDay: nil)!
        #expect(Statistics.completion(of: habits, range: days, today: monday).percentage == 50)
    }

    @Test("Nothing due gives no percentage, and halves round like Statistics")
    func percentages() {
        #expect(Statistics.completion(of: [], range: today...today, today: today).percentage == nil)
        #expect(Completion(completed: 1, due: 3).percentage == 33)
        #expect(Completion(completed: 2, due: 3).percentage == 67)
        #expect(Completion(completed: 1, due: 8).percentage == 12)
        #expect(Completion(completed: 3, due: 8).percentage == 38)
        #expect(Completion(completed: 5, due: 5).percentage == 100)
        #expect(Completion(completed: 0, due: 5).percentage == 0)
    }
}

@Suite("Snapping to date lines (DV-16, M4-46)")
struct DayLinesTests {
    private let yesterday = today.adding(days: -1)

    private func line(near place: Double, end: Double = 2_000) -> LocalDay? {
        DayLines.line(near: place, lines: [yesterday: 0, today: 1_000], end: end, spareAtEnd: 24)?.day
    }

    @Test("It settles on a line within a row of it, from either side")
    func near() {
        #expect(line(near: 950) == today)
        #expect(line(near: 1_059) == today)
        #expect(line(near: 40) == yesterday)
    }

    @Test("Anywhere else the list stops where it is")
    func far() {
        #expect(line(near: 500) == nil)
        #expect(line(near: 939) == nil)
        #expect(line(near: 1_061) == nil)
    }

    @Test("The last rows can always be reached")
    func end() {
        // Today is only a little taller than the screen.
        #expect(line(near: 1_050, end: 1_050) == nil)
        #expect(line(near: 1_300, end: 1_050) == nil)
        #expect(line(near: 1_020, end: 1_050) == today)
        // Today fits on the screen, with only empty space under it.
        #expect(line(near: 1_024, end: 1_024) == today)
    }
}
