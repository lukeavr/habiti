import Foundation
import Testing
@testable import HabitiCore

// M2: the full schedule engine, quotas, pauses, streaks, milestones, feedback and reminders
// (spec sections 3.2 to 3.6 and 5, acceptance criteria M2-01 to M2-04 and M2-12).

private let monday = d(2026, 12, 21)

private func rules(
    _ frequency: Frequency,
    start: LocalDay = monday,
    times: [WallClockTime] = [],
    tracking: Tracking = .simple,
    cycle: Cycle? = nil,
    end: ScheduleEnd = .never,
    pauses: [ClosedRange<LocalDay>] = []
) -> HabitRules {
    HabitRules(
        start: start,
        end: end,
        versions: [HabitVersion(effectiveFrom: start, frequency: frequency, times: times, tracking: tracking, cycle: cycle)],
        pauses: pauses
    )
}

private func done(_ days: [LocalDay], slot: WallClockTime? = nil) -> [LogEntry] {
    days.map { LogEntry(day: $0, kind: .slotDone, slot: slot) }
}

private func dueDays(_ rules: HabitRules, _ first: LocalDay, _ count: Int) -> [Int] {
    (0..<count).map { first.adding(days: $0) }.filter(rules.isDue(on:)).map { first.days(until: $0) }
}

@Suite("Custom schedules (SCH-01 to SCH-06, OCC-03, OCC-04)")
struct CustomScheduleTests {
    @Test("M2-02 every 2 days, for 3 weeks, then rest 1 month")
    func designFigure8Example() {
        let habit = rules(.everyNDays(2), cycle: Cycle(on: CalendarSpan(3, .weeks), off: CalendarSpan(1, .months)))
        // The 14-day preview: every other day from the start.
        #expect(dueDays(habit, monday, 14) == [0, 2, 4, 6, 8, 10, 12])
        // Active for 3 weeks (21 Dec to 10 Jan): due on 21 Dec ... 10 Jan (days 0 to 20, even).
        #expect(habit.isDue(on: d(2027, 1, 10)))
        // Rest for 1 month: 11 Jan to 10 Feb.
        #expect(habit.occurrences(from: d(2027, 1, 11), through: d(2027, 2, 10)).isEmpty)
        // Active again from 11 Feb, still counting every 2 days from the start date (day 52).
        #expect(habit.isDue(on: d(2027, 2, 11)))
        #expect(!habit.isDue(on: d(2027, 2, 12)))
    }

    @Test("Two days on, two days off: daily with a 2-day cycle")
    func twoOnTwoOff() {
        let habit = rules(.everyDay, cycle: Cycle(on: CalendarSpan(2, .days), off: CalendarSpan(2, .days)))
        #expect(dueDays(habit, monday, 10) == [0, 1, 4, 5, 8, 9])
    }

    @Test("Every 2 weeks on Monday and Thursday counts calendar weeks from the start's week")
    func everyTwoWeeks() {
        // Starts on a Wednesday: this week's Thursday is due, next week is off.
        let habit = rules(.everyNWeeks(2, on: [.monday, .thursday]), start: d(2026, 12, 23))
        let due = habit.occurrences(from: d(2026, 12, 21), through: d(2027, 1, 17))
        #expect(due == [d(2026, 12, 24), d(2027, 1, 4), d(2027, 1, 7)])
    }

    @Test("OCC-03 every 2 months on the 31st falls on the last day of 30-day months")
    func everyTwoMonths() {
        let habit = rules(.everyNMonths(2, onDay: 31), start: d(2027, 1, 1))
        let due = habit.occurrences(from: d(2027, 1, 1), through: d(2027, 12, 31))
        #expect(due == [d(2027, 1, 31), d(2027, 3, 31), d(2027, 5, 31), d(2027, 7, 31), d(2027, 9, 30), d(2027, 11, 30)])
    }

    @Test("OCC-03 monthly on the 29th, 30th and 31st in February of leap and other years")
    func februaryMonthEnds() {
        for date in [29, 30, 31] {
            let habit = rules(.monthly(onDay: date), start: d(2027, 1, 1))
            #expect(habit.isDue(on: d(2027, 2, 28)))
            #expect(habit.isDue(on: d(2028, 2, 29)))
            #expect(!habit.isDue(on: d(2028, 2, 28)))
            // 30-day months: the 30th for the 30th and the 31st.
            #expect(habit.isDue(on: d(2027, 4, date == 29 ? 29 : 30)))
        }
    }

    @Test("Yearly on 29 February falls on 28 February in other years")
    func yearlyLeapDay() {
        let habit = rules(.yearly(every: 1, month: 2, day: 29), start: d(2027, 1, 1))
        #expect(habit.isDue(on: d(2027, 2, 28)))
        #expect(habit.isDue(on: d(2028, 2, 29)))
        #expect(!habit.isDue(on: d(2028, 2, 28)))
        let everyOther = rules(.yearly(every: 2, month: 6, day: 1), start: d(2027, 1, 1))
        #expect(everyOther.isDue(on: d(2027, 6, 1)))
        #expect(!everyOther.isDue(on: d(2028, 6, 1)))
        #expect(everyOther.isDue(on: d(2029, 6, 1)))
    }

    @Test("SCH-05 a 10-day pattern grid with days 1, 2, 3, 6 and 7 ticked")
    func patternGrid() {
        let habit = rules(.pattern(length: 10, days: [1, 2, 3, 6, 7]))
        #expect(dueDays(habit, monday, 20) == [0, 1, 2, 5, 6, 10, 11, 12, 15, 16])
    }

    @Test("OCC-04 a cycle in months counts calendar months from the start date")
    func monthCycle() {
        let habit = rules(.everyDay, start: d(2027, 1, 31), cycle: Cycle(on: CalendarSpan(1, .months), off: CalendarSpan(1, .months)))
        #expect(habit.isDue(on: d(2027, 2, 27)))
        // 31 January + 1 month = 28 February, when the rest starts.
        #expect(!habit.isDue(on: d(2027, 2, 28)))
        #expect(!habit.isDue(on: d(2027, 3, 27)))
        #expect(habit.isDue(on: d(2027, 3, 28)))
    }

    @Test("SCH-04 a schedule that can never be due is found")
    func neverDue() {
        let ended = rules(.monthly(onDay: 15), start: d(2027, 1, 16), end: .onDate(d(2027, 2, 10)))
        #expect(ended.firstDueDay(onOrAfter: d(2027, 1, 16)) == nil)
        let fine = rules(.monthly(onDay: 15), start: d(2027, 1, 16))
        #expect(fine.firstDueDay(onOrAfter: d(2027, 1, 16)) == d(2027, 2, 15))
    }

    @Test("SCH-06 every kind of schedule round-trips through RRULE text")
    func rruleRoundTrip() {
        let cases: [(Frequency, Cycle?, String)] = [
            (.everyNWeeks(2, on: [.monday, .thursday]), nil, "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH"),
            (.everyNMonths(3, onDay: 31), nil, "FREQ=MONTHLY;INTERVAL=3;BYMONTHDAY=31"),
            (.yearly(every: 1, month: 2, day: 29), nil, "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29"),
            (.quota(times: 3, per: .week), nil, "FREQ=WEEKLY;X-HABITI-QUOTA=3"),
            (.quota(times: 10, per: .month), nil, "FREQ=MONTHLY;X-HABITI-QUOTA=10"),
            (.afterCompletion(CalendarSpan(4, .days)), nil, "FREQ=DAILY;X-HABITI-AFTER=4D"),
            (.pattern(length: 10, days: [1, 2, 3, 6, 7]), nil, "FREQ=DAILY;X-HABITI-PATTERN=10:1,2,3,6,7"),
            (.everyNDays(2), Cycle(on: CalendarSpan(3, .weeks), off: CalendarSpan(1, .months)), "FREQ=DAILY;INTERVAL=2;X-HABITI-CYCLE=3W/1M"),
        ]
        for (frequency, cycle, text) in cases {
            #expect(RRule.text(for: frequency, cycle: cycle) == text)
            let parsed = RRule.parse(text)
            #expect(parsed?.frequency == frequency)
            #expect(parsed?.cycle == cycle)
        }
        #expect(RRule.parse("FREQ=DAILY;X-HABITI-PATTERN=40:1") == nil)
        #expect(RRule.parse("FREQ=WEEKLY;X-HABITI-QUOTA=9") == nil)
    }

    @Test("SCH-01 presets are recognised, with Custom for everything else")
    func presets() {
        #expect(SchedulePreset(.quota(times: 3, per: .week)) == .timesPerWeek)
        #expect(SchedulePreset(.quota(times: 3, per: .month)) == .custom)
        #expect(SchedulePreset(.afterCompletion(CalendarSpan(4, .days))) == .afterCompletion)
        #expect(SchedulePreset(.pattern(length: 4, days: [1])) == .pattern)
        #expect(SchedulePreset(.everyDay, cycle: Cycle(on: CalendarSpan(2, .days), off: CalendarSpan(2, .days))) == .custom)
        #expect(SchedulePreset(.everyNWeeks(2, on: [.monday])) == .custom)
    }
}

@Suite("Repeat after last completion (design 4.5, DV-13)")
struct AfterCompletionTests {
    let plants = rules(.afterCompletion(CalendarSpan(4, .days)))

    @Test("Due on the start day, then 4 days after each completion")
    func dueAfterCompletion() {
        let history = HabitHistory(rules: plants, logs: done([monday]))
        let due = history.rules.occurrences(from: monday, through: monday.adding(days: 8))
        // Done Monday: next due Friday (day 4), and every day after until done.
        #expect(due == [monday, monday.adding(days: 4), monday.adding(days: 5), monday.adding(days: 6), monday.adding(days: 7), monday.adding(days: 8)])
    }

    @Test("A missed target day fails, and the habit stays due each day until done")
    func missedDaysFail() {
        let history = HabitHistory(rules: plants, logs: done([monday, monday.adding(days: 6)]))
        let streaks = history.streaks(today: monday.adding(days: 8))
        // Done day 0 (complete), due days 4 and 5 failed, done day 6 (complete), day 7 not due.
        #expect(streaks.currentPerfect == 1)
        #expect(streaks.bestPerfect == 1)
        // The count restarts from the actual completion: due again on day 10.
        #expect(!history.rules.isDue(on: monday.adding(days: 9)))
        #expect(history.rules.isDue(on: monday.adding(days: 10)))
    }

    @Test("DV-13 an early completion counts as the completion and restarts the count")
    func earlyCompletion() {
        let history = HabitHistory(rules: plants, logs: done([monday, monday.adding(days: 3)]))
        // Watered a day early: day 3 counts, and the next is due on day 7, not day 4.
        #expect(history.rules.isDue(on: monday.adding(days: 3)))
        #expect(!history.rules.isDue(on: monday.adding(days: 4)))
        #expect(history.rules.isDue(on: monday.adding(days: 7)))
        #expect(history.streaks(today: monday.adding(days: 5)).currentPerfect == 2)
    }

    @Test("Due again 2 weeks after the last completion")
    func weeks() {
        let habit = rules(.afterCompletion(CalendarSpan(2, .weeks)))
        let history = HabitHistory(rules: habit, logs: done([monday]))
        #expect(!history.rules.isDue(on: monday.adding(days: 13)))
        #expect(history.rules.isDue(on: monday.adding(days: 14)))
    }
}

@Suite("Quotas (spec 3.2, 3.3, DV-02, PRF-05)")
struct QuotaTests {
    let threePerWeek = rules(.quota(times: 3, per: .week))

    @Test("M2-03 a 3 times per week habit shows 1 of 3 after one log, and is complete after three")
    func threeTimesPerWeek() {
        var history = HabitHistory(rules: threePerWeek, logs: done([monday]))
        var progress = history.quotaProgress(containing: monday.adding(days: 1))!
        #expect(progress.doneCount == 1)
        #expect(progress.times == 3)
        #expect(progress.per == .week)
        #expect(progress.state == .inProgress)
        #expect(!progress.isMet)

        history = HabitHistory(rules: threePerWeek, logs: done([monday, monday.adding(days: 2), monday.adding(days: 4)]))
        progress = history.quotaProgress(containing: monday.adding(days: 5))!
        #expect(progress.isMet)
        #expect(progress.state == .complete)
        // Complete for the rest of the week, and can still be logged.
        #expect(history.displayState(on: monday.adding(days: 6)) == .complete)
        #expect(history.rules.isDue(on: monday.adding(days: 6)))
    }

    @Test("Two logs on the same day count as one day")
    func sameDayCountsOnce() {
        let history = HabitHistory(rules: threePerWeek, logs: done([monday, monday]))
        #expect(history.quotaProgress(containing: monday)!.doneCount == 1)
    }

    @Test("A quota period is partial at half the quota, rounded up, and counts in weeks")
    func partialAndUnits() {
        // Week 1: 3 days (complete). Week 2: 2 days (partial: 2 of 3 is at least 50% rounded up).
        // Week 3: 1 day (failed).
        let logs = done([monday, monday.adding(days: 1), monday.adding(days: 2),
                         monday.adding(days: 7), monday.adding(days: 8),
                         monday.adding(days: 14)])
        let history = HabitHistory(rules: threePerWeek, logs: logs)
        let (closed, open) = history.occurrences(through: monday.adding(days: 21))
        #expect(closed.map(\.outcome) == [.complete, .partial, .failed])
        #expect(open?.outcome == nil)
        #expect(history.streakUnit(today: monday) == .weeks)
        let streaks = history.streaks(today: monday.adding(days: 14))
        #expect(streaks.currentPerfect == 0)
        #expect(streaks.currentPartial == 2)
        #expect(QuotaPeriods.partialDays(times: 3, partialMinimum: 0.5) == 2)
        #expect(QuotaPeriods.partialDays(times: 4, partialMinimum: 0.5) == 2)
    }

    @Test("A monthly quota uses calendar months and counts in months")
    func monthly() {
        let habit = rules(.quota(times: 2, per: .month), start: d(2027, 1, 1))
        let history = HabitHistory(rules: habit, logs: done([d(2027, 1, 5), d(2027, 1, 30), d(2027, 2, 1)]))
        let (closed, open) = history.occurrences(through: d(2027, 2, 10))
        #expect(closed.map(\.outcome) == [.complete])
        #expect(open?.first == d(2027, 2, 1))
        #expect(history.streakUnit(today: d(2027, 2, 10)) == .months)
    }

    @Test("A week paused too long to reach the quota is not due")
    func pausedWeek() {
        let habit = rules(.quota(times: 3, per: .week), pauses: [monday.adding(days: 7)...monday.adding(days: 11)])
        let history = HabitHistory(rules: habit, logs: done([monday, monday.adding(days: 1), monday.adding(days: 2)]))
        // Week 2 has only 2 active days: not due, so it neither adds to nor breaks the streak.
        let (closed, _) = history.occurrences(through: monday.adding(days: 14))
        #expect(closed.count == 1)
        #expect(history.streaks(today: monday.adding(days: 14)).currentPerfect == 1)
    }

    @Test("PRF-05 quota habits sit in Any time but are left out of the day's due habits")
    func dayPlan() {
        let quotaID = UUID()
        let dailyID = UUID()
        let plan = DayPlanner.plan(day: monday, today: monday, habits: [
            PlannedHabit(id: quotaID, sortOrder: 0, rules: threePerWeek),
            PlannedHabit(id: dailyID, sortOrder: 1, rules: rules(.everyDay)),
        ])
        #expect(plan.anyTime == [quotaID, dailyID])
        #expect(plan.due == [dailyID])
        #expect(plan.notDue.isEmpty)
    }

    @Test("Quota habits are always any time")
    func noTimes() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .quota(times: 3, per: .week), times: [t(7, 0)])
        #expect(version.isAnyTime)
    }
}

@Suite("Streaks (STK-01 to STK-07, design Figure 10)")
struct M2StreakTests {
    @Test("M2-04 perfect and partial streaks match design Figure 10's ten-day example")
    func figure10() {
        // Days 1 to 10: complete, complete, partial, complete, complete, failed, complete,
        // complete, partial, complete.
        let reading = Measure(unitSingular: "page", unitPlural: "pages", target: 20)
        let habit = rules(.everyDay, tracking: .measured(reading))
        let amounts: [Double] = [20, 20, 10, 20, 20, 0, 20, 20, 10, 20]
        let logs = amounts.enumerated().compactMap { index, amount in
            amount > 0 ? LogEntry(day: monday.adding(days: index), kind: .amount, amount: amount) : nil
        }
        let perfect = [1, 2, 0, 1, 2, 0, 1, 2, 0, 1]
        let partial = [1, 2, 3, 4, 5, 0, 1, 2, 3, 4]
        for index in 0..<10 {
            // The streaks once each day has closed, with nothing logged yet the next day.
            let history = HabitHistory(rules: habit, logs: logs.filter { $0.day <= monday.adding(days: index) })
            let streaks = history.streaks(today: monday.adding(days: index + 1))
            #expect(streaks.currentPerfect == perfect[index], "perfect on day \(index + 1)")
            #expect(streaks.currentPartial == partial[index], "partial on day \(index + 1)")
        }
        let final = HabitHistory(rules: habit, logs: logs).streaks(today: monday.adding(days: 10))
        #expect(final.bestPerfect == 2)
        #expect(final.bestPartial == 5)
    }

    @Test("STK-06 a log for a past day rescues a streak straight away")
    func pastLogRescues() {
        let habit = rules(.everyDay)
        let today = monday.adding(days: 3)
        let gap = HabitHistory(rules: habit, logs: done([monday, monday.adding(days: 2)]))
        #expect(gap.streaks(today: today).currentPerfect == 1)
        let fixed = HabitHistory(rules: habit, logs: done([monday, monday.adding(days: 1), monday.adding(days: 2)]))
        #expect(fixed.streaks(today: today).currentPerfect == 3)
    }

    @Test("STK-05 streak units follow the schedule")
    func units() {
        #expect(HabitHistory(rules: rules(.everyDay), logs: []).streakUnit(today: monday) == .days)
        #expect(HabitHistory(rules: rules(.weekdays), logs: []).streakUnit(today: monday) == .occurrences)
        #expect(HabitHistory(rules: rules(.quota(times: 2, per: .month)), logs: []).streakUnit(today: monday) == .months)
        let cycled = rules(.everyDay, cycle: Cycle(on: CalendarSpan(2, .days), off: CalendarSpan(1, .days)))
        #expect(HabitHistory(rules: cycled, logs: []).streakUnit(today: monday) == .occurrences)
    }

    @Test("STK-07 milestones: 7, 30, every 100, and every year to 5 years")
    func milestones() {
        #expect(Milestones.reached(before: 6, after: 7) == 7)
        #expect(Milestones.reached(before: 7, after: 8) == nil)
        #expect(Milestones.reached(before: 29, after: 30) == 30)
        #expect(Milestones.reached(before: 1_824, after: 1_825) == 1_825)
        #expect(Milestones.reached(before: 199, after: 200) == 200)
        #expect(Milestones.reached(before: 364, after: 365) == 365)
        #expect(Milestones.reached(before: 1_825, after: 1_899) == nil)
        #expect(Milestones.reached(before: 2_099, after: 2_100) == 2_100)
        #expect(Milestones.values.prefix(8) == [7, 30, 100, 200, 300, 365, 400, 500])
        #expect(Milestones.highest(atMost: 120) == 100)
        #expect(Milestones.next(after: 7) == 30)
        #expect(Milestones.next(after: 300) == 365)
        #expect(Milestones.next(after: 365) == 400)
        #expect(Milestones.next(after: 10_000) == nil)
    }

    @Test("MIL-06 each perfect run has its own start day, so a regrown milestone celebrates again")
    func runStart() {
        let habit = rules(.everyDay)
        let first = HabitHistory(rules: habit, logs: done((0..<7).map { monday.adding(days: $0) }))
        let summary = first.streaks(today: monday.adding(days: 6))
        #expect(summary.currentPerfect == 7)
        #expect(summary.currentPerfectStart == monday)
        // Broken on day 7, then regrown from day 8.
        let regrown = HabitHistory(rules: habit, logs: done((0..<7).map { monday.adding(days: $0) } + (8..<15).map { monday.adding(days: $0) }))
        let again = regrown.streaks(today: monday.adding(days: 14))
        #expect(again.currentPerfect == 7)
        #expect(again.currentPerfectStart == monday.adding(days: 8))
    }
}

@Suite("Pauses (PAU-01 to PAU-03, M2-12)")
struct PauseTests {
    @Test("M2-12 a paused habit leaves Day view, returns after the date, and keeps its streak")
    func pauseUntilDate() {
        let id = UUID()
        let pause = monday.adding(days: 3)...monday.adding(days: 6)
        let habit = rules(.everyDay, times: [t(7, 0)], pauses: [pause])
        let history = HabitHistory(rules: habit, logs: done((0..<3).map { monday.adding(days: $0) } + [monday.adding(days: 7)], slot: t(7, 0)))

        // While paused: not due, so not on the timeline, but listed under Not due today.
        let paused = DayPlanner.plan(day: monday.adding(days: 4), today: monday.adding(days: 4), habits: [PlannedHabit(id: id, sortOrder: 0, rules: habit)])
        #expect(paused.timed.isEmpty)
        #expect(paused.notDue == [id])
        #expect(habit.pause(containing: monday.adding(days: 4)) == pause)

        // After the pause: back on the timeline with its streak intact.
        let back = DayPlanner.plan(day: monday.adding(days: 7), today: monday.adding(days: 7), habits: [PlannedHabit(id: id, sortOrder: 0, rules: habit)])
        #expect(back.timed.first?.habitIDs == [id])
        #expect(history.streaks(today: monday.adding(days: 7)).currentPerfect == 4)
    }

    @Test("M2-12 a paused habit gets no reminders")
    func noReminders() {
        let habit = rules(.everyDay, times: [t(7, 0)], pauses: [monday...monday.adding(days: 2)])
        let reminder = ReminderHabit(id: UUID(), sortOrder: 0, history: HabitHistory(rules: habit, logs: []), reminderOn: true, isActive: true)
        let clock = DayClock(timeZone: london)
        let planned = ReminderPlanner.plan(habits: [reminder], now: utc(2026, 12, 21, 0, 0), clock: clock, summaryTime: nil)
        #expect(planned.map(\.fireAt).min() == utc(2026, 12, 24, 7, 0))
    }

    @Test("Until I resume pauses run to the distant future")
    func openPause() {
        let habit = rules(.everyDay, pauses: [monday.adding(days: 1)...LocalDay.distantFuture])
        #expect(habit.isDue(on: monday))
        #expect(!habit.isDue(on: d(2040, 1, 1)))
        #expect(!habit.isActive(on: d(2040, 1, 1)))
    }
}

@Suite("Perfect days, day scores and shading (PRF-01 to PRF-05)")
struct PerfectDayTests {
    @Test("PRF-03 day scores and the four shading steps")
    func scores() {
        #expect(DayScore.score([.complete, .partial, .failed, .failed]) == 0.375)
        #expect(DayScore.shading(0) == .none)
        #expect(DayScore.shading(0.375) == .some)
        #expect(DayScore.shading(0.5) == .most)
        #expect(DayScore.shading(0.99) == .most)
        #expect(DayScore.shading(1) == .all)
        #expect(DayScore.score([]) == nil)
        #expect(DayScore.shading(nil) == .none)
    }

    @Test("PRF-04 today's open occurrences count as 0 until done")
    func todayFillsUp() {
        #expect(DayScore.score([.complete, nil, nil, nil]) == 0.25)
    }

    @Test("PRF-02 a perfect day needs every due habit complete; days with nothing due are skipped")
    func overall() {
        #expect(DayScore.isPerfect([.complete, .complete]))
        #expect(!DayScore.isPerfect([.complete, .partial]))
        #expect(!DayScore.isPerfect([]))
        let days: [[Outcome?]] = [[.complete, .complete], [], [.complete, .partial], [.failed], [.complete], [.complete, nil]]
        let summary = DayScore.overallStreaks(days: days, lastIsOpen: true)
        #expect(summary.currentPerfect == 1)
        #expect(summary.currentPartial == 1)
        #expect(summary.bestPerfect == 1)
        #expect(summary.bestPartial == 2)
    }
}

@Suite("Which feedback plays (spec 3.6, FBK-01)")
struct FeedbackTests {
    func decide(
        past: Bool = false,
        before: ProgressState = .toDo,
        after: ProgressState = .complete,
        milestone: Int? = nil,
        perfectBefore: Bool = false,
        perfectAfter: Bool = false,
        early: Bool = false
    ) -> FeedbackDecision {
        FeedbackRules.decide(isPastDay: past, before: before, after: after, milestone: milestone,
                             perfectDayBefore: perfectBefore, perfectDayAfter: perfectAfter, early: early)
    }

    @Test("Only the highest priority plays")
    func priority() {
        #expect(decide(milestone: 7, perfectAfter: true, early: true) == .moment(.milestone))
        #expect(decide(perfectAfter: true, early: true) == .moment(.perfectDay))
        #expect(decide(early: true) == .moment(.early))
        #expect(decide() == .moment(.normal))
        #expect(decide(after: .partial) == .moment(.partial))
        #expect(decide(before: .inProgress, after: .partial) == .moment(.partial))
    }

    @Test("FBK-01 past days and logs that don't change the outcome play only the tick")
    func ticks() {
        #expect(decide(past: true) == .tick)
        #expect(decide(past: true, milestone: 30) == .moment(.milestone))
        #expect(decide(before: .complete, after: .complete) == .tick)
        #expect(decide(before: .partial, after: .partial) == .tick)
        #expect(decide(before: .toDo, after: .inProgress) == .tick)
    }

    @Test("Early means before the earliest slot not yet done; untimed habits are never early")
    func early() {
        #expect(FeedbackRules.isEarly(slots: [t(7, 0)], doneBefore: [], now: t(6, 45)))
        #expect(!FeedbackRules.isEarly(slots: [t(7, 0)], doneBefore: [], now: t(7, 0)))
        #expect(!FeedbackRules.isEarly(slots: [t(7, 0)], doneBefore: [], now: t(7, 30)))
        #expect(!FeedbackRules.isEarly(slots: [nil], doneBefore: [], now: t(6, 0)))
        // 07:00 is done, so 12:00 is the earliest undone slot.
        #expect(FeedbackRules.isEarly(slots: [t(7, 0), t(12, 0)], doneBefore: [t(7, 0)], now: t(9, 0)))
        // With a 03:00 day boundary, 01:00 is late in the day, so 23:00 is early for it.
        #expect(FeedbackRules.isEarly(slots: [t(1, 0)], doneBefore: [], now: t(23, 0), dayStart: t(3, 0)))
    }
}

@Suite("Reminders (NTF-01 to NTF-03, EVE-01, spec 5.2)")
struct ReminderTests {
    let clock = DayClock(timeZone: london)

    func reminder(_ rules: HabitRules, logs: [LogEntry] = [], on: Bool = true, active: Bool = true, order: Int = 0) -> ReminderHabit {
        ReminderHabit(id: UUID(), sortOrder: order, history: HabitHistory(rules: rules, logs: logs), reminderOn: on, isActive: active)
    }

    @Test("NTF-01 one reminder per timed slot, skipping done slots, habits with reminders off and archived habits")
    func slots() {
        let meditate = reminder(rules(.everyDay, times: [t(7, 0), t(19, 0)]), logs: done([monday], slot: t(7, 0)))
        let off = reminder(rules(.everyDay, times: [t(8, 0)]), on: false)
        let archived = reminder(rules(.everyDay, times: [t(9, 0)]), active: false)
        let planned = ReminderPlanner.plan(habits: [meditate, off, archived], now: utc(2026, 12, 21, 6, 0), clock: clock, summaryTime: nil)
        let today = planned.filter { $0.fireAt < utc(2026, 12, 22, 0, 0) }
        #expect(today.map(\.fireAt) == [utc(2026, 12, 21, 19, 0)])
        #expect(today.first?.id == ReminderPlanner.slotID(habitID: meditate.id, day: monday, time: t(19, 0)))
        #expect(today.first?.id.hasPrefix(ReminderPlanner.slotPrefix(habitID: meditate.id, day: monday)) == true)
    }

    @Test("M2-05 a 07:00 reminder fires at 07:00, and times already past aren't scheduled")
    func sevenOClock() {
        let habit = reminder(rules(.everyDay, times: [t(7, 0)]))
        let planned = ReminderPlanner.plan(habits: [habit], now: utc(2026, 12, 21, 7, 30), clock: clock, summaryTime: nil)
        #expect(planned.first?.fireAt == utc(2026, 12, 22, 7, 0))
        #expect(planned.count == 7) // 22 to 28 December
    }

    @Test("NTF-02 at most 60 slot reminders, the soonest first, plus up to 4 evening summaries")
    func limit() {
        let habits = (0..<12).map { index in reminder(rules(.everyDay, times: [t(8 + index, 0)]), order: index) }
        let planned = ReminderPlanner.plan(habits: habits, now: utc(2026, 12, 21, 0, 0), clock: clock, summaryTime: t(20, 0))
        let slots = planned.filter { if case .slot = $0.kind { return true } else { return false } }
        let summaries = planned.filter { if case .summary = $0.kind { return true } else { return false } }
        #expect(slots.count == 60)
        #expect(summaries.count == 4)
        #expect(planned.count <= 64)
        #expect(slots.map(\.fireAt) == slots.map(\.fireAt).sorted())
        #expect(Set(planned.map(\.id)).count == planned.count)
    }

    @Test("M2-07 EVE-01 the evening summary counts what's left, and isn't sent when nothing is")
    func summary() {
        let a = reminder(rules(.everyDay), order: 0)
        let b = reminder(rules(.everyDay), order: 1)
        let c = reminder(rules(.everyDay), logs: done([monday]), order: 2)
        let quota = reminder(rules(.quota(times: 3, per: .week)), order: 3)
        let planned = ReminderPlanner.plan(habits: [a, b, c, quota], now: utc(2026, 12, 21, 12, 0), clock: clock, summaryTime: t(20, 0))
        guard case .summary(let day, let left, let ids) = planned.first(where: { $0.id == ReminderPlanner.summaryID(day: monday) })?.kind else {
            Issue.record("No summary for today")
            return
        }
        #expect(day == monday)
        #expect(left == 2)
        #expect(ids == [a.id, b.id])

        let allDone = reminder(rules(.everyDay), logs: done([monday]))
        let none = ReminderPlanner.plan(habits: [allDone], now: utc(2026, 12, 21, 12, 0), clock: clock, summaryTime: t(20, 0))
        #expect(!none.contains { $0.id == ReminderPlanner.summaryID(day: monday) })
        #expect(ReminderPlanner.plan(habits: [], now: utc(2026, 12, 21, 12, 0), clock: clock, summaryTime: t(20, 0)).isEmpty)
    }

    @Test("DAY-04 a reminder at 01:30 on the day the clocks go forward fires at 02:00")
    func daylightSaving() {
        let start = d(2027, 3, 27)
        let habit = reminder(rules(.everyDay, start: start, times: [t(1, 30)]))
        let planned = ReminderPlanner.plan(habits: [habit], now: utc(2027, 3, 27, 12, 0), clock: clock, summaryTime: nil)
        // 28 March 2027: 01:00 GMT becomes 02:00 BST, so 01:30 doesn't exist. 02:00 BST is 01:00 UTC.
        #expect(planned.first?.fireAt == utc(2027, 3, 28, 1, 0))
        // The next day, 01:30 BST is 00:30 UTC.
        #expect(planned.dropFirst().first?.fireAt == utc(2027, 3, 29, 0, 30))
    }

    @Test("DAY-01 with a 03:00 boundary, a 01:30 slot fires after midnight, on the next calendar date")
    func boundary() {
        var boundaries = DayBoundaryHistory(initial: t(3, 0))
        boundaries = DayBoundaryHistory(initial: t(3, 0), changes: boundaries.changes)
        let lateClock = DayClock(timeZone: london, boundaries: boundaries)
        let habit = reminder(rules(.everyDay, times: [t(1, 30)]))
        let planned = ReminderPlanner.plan(habits: [habit], now: utc(2026, 12, 21, 12, 0), clock: lateClock, summaryTime: nil)
        #expect(planned.first?.fireAt == utc(2026, 12, 22, 1, 30))
        if case .slot(_, let day, _) = planned.first?.kind {
            #expect(day == monday)
        }
    }

    @Test("Snooze: 10 minutes, 1 hour, or this evening, which is hidden after the summary time")
    func snooze() {
        let now = utc(2026, 12, 21, 7, 0)
        #expect(ReminderPlanner.Snooze.tenMinutes.fireDate(after: now, clock: clock, summaryTime: t(20, 0)) == utc(2026, 12, 21, 7, 10))
        #expect(ReminderPlanner.Snooze.oneHour.fireDate(after: now, clock: clock, summaryTime: t(20, 0)) == utc(2026, 12, 21, 8, 0))
        #expect(ReminderPlanner.Snooze.thisEvening.fireDate(after: now, clock: clock, summaryTime: t(20, 0)) == utc(2026, 12, 21, 20, 0))
        #expect(ReminderPlanner.Snooze.thisEvening.fireDate(after: utc(2026, 12, 21, 21, 0), clock: clock, summaryTime: t(20, 0)) == nil)
    }
}
