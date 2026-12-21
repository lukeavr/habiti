import Foundation
import Testing
@testable import HabitiCore

/// STK-01 to STK-04 (functional spec section 3.4).
@Suite("Streaks (STK-01 to STK-04)")
struct StreakTests {
    @Test("STK-01 perfect counts complete runs; partial counts complete or partial runs")
    func perfectAndPartial() {
        let summary = StreakCalculator.summarize(closed: [.complete, .partial, .complete, .complete])
        #expect(summary.currentPerfect == 2)
        #expect(summary.currentPartial == 4)
    }

    @Test("STK-01 a failed occurrence breaks both streaks")
    func failureBreaksBoth() {
        let summary = StreakCalculator.summarize(closed: [.complete, .complete, .failed, .partial])
        #expect(summary.currentPerfect == 0)
        #expect(summary.currentPartial == 1)
        #expect(summary.bestPerfect == 2)
        #expect(summary.bestPartial == 2)
    }

    @Test("STK-02 an open occurrence with nothing logged doesn't break the streak")
    func openDoesNotBreak() {
        let summary = StreakCalculator.summarize(closed: [.complete, .complete], open: nil)
        #expect(summary.currentPerfect == 2)
        #expect(summary.currentPartial == 2)
    }

    @Test("STK-02 today counts once complete (perfect) or at least partial (partial)")
    func openAddsWhenDone() {
        let complete = StreakCalculator.summarize(closed: [.complete], open: .complete)
        #expect(complete.currentPerfect == 2)
        #expect(complete.currentPartial == 2)

        let partial = StreakCalculator.summarize(closed: [.complete], open: .partial)
        #expect(partial.currentPerfect == 1)
        #expect(partial.currentPartial == 2)
    }

    @Test("STK-03 not-due days neither add to nor break a streak")
    func notDueDaysAreSkipped() {
        // Weekdays habit from Monday 1 March 2027, done every weekday for two weeks.
        let schedule = Schedule(frequency: .weekdays, start: d(2027, 3, 1))
        let done = Set(dueDays(schedule, d(2027, 3, 1), d(2027, 3, 12)))
        // Checked on Monday 15 March, before it is done: the weekend in between doesn't matter.
        let summary = StreakCalculator.summarize(schedule: schedule, doneDays: done, today: d(2027, 3, 15))
        #expect(summary.currentPerfect == 10)
    }

    @Test("STK-03 a missed due day breaks the streak; days during a pause don't")
    func pausesDoNotBreak() {
        let start = d(2027, 3, 1)
        let schedule = Schedule(frequency: .everyDay, start: start, pauses: [d(2027, 3, 4)...d(2027, 3, 6)])
        let done = Set([1, 2, 3, 7, 8].map { d(2027, 3, $0) })
        let summary = StreakCalculator.summarize(schedule: schedule, doneDays: done, today: d(2027, 3, 9))
        #expect(summary.currentPerfect == 5)

        let missed = done.subtracting([d(2027, 3, 7)])
        let broken = StreakCalculator.summarize(schedule: schedule, doneDays: missed, today: d(2027, 3, 9))
        #expect(broken.currentPerfect == 1)
        #expect(broken.bestPerfect == 3)
    }

    @Test("STK-02 today being done adds one; not done yet adds nothing")
    func todayInDailyHabit() {
        let start = d(2027, 3, 1)
        let schedule = Schedule(frequency: .everyDay, start: start)
        let pastDone = Set((1...4).map { d(2027, 3, $0) })
        let notYet = StreakCalculator.summarize(schedule: schedule, doneDays: pastDone, today: d(2027, 3, 5))
        #expect(notYet.currentPerfect == 4)
        let doneToday = StreakCalculator.summarize(
            schedule: schedule, doneDays: pastDone.union([d(2027, 3, 5)]), today: d(2027, 3, 5))
        #expect(doneToday.currentPerfect == 5)
        #expect(doneToday.bestPerfect == 5)
    }

    @Test("STK-04 the best streak is the longest run ever recorded")
    func bestStreak() {
        let summary = StreakCalculator.summarize(
            closed: [.complete, .complete, .complete, .failed, .complete, .partial, .complete])
        #expect(summary.bestPerfect == 3)
        #expect(summary.bestPartial == 3)
        #expect(summary.currentPerfect == 1)
        #expect(summary.currentPartial == 3)
    }

    @Test("No occurrences means no streak")
    func empty() {
        #expect(StreakCalculator.summarize(closed: []) == StreakSummary())
    }
}
