import Foundation
import Testing
@testable import HabitiCore

private let reading = Measure(unitSingular: "page", unitPlural: "pages", target: 20)

private func readHabit(start: LocalDay) -> HabitRules {
    HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: .everyDay, tracking: .measured(reading))])
}

/// Outcomes (spec 3.3) and logging (M1).
@Suite("Outcomes and logging (OUT, LOG, SYN)")
struct OutcomeTests {
    let monday = d(2026, 12, 21)

    @Test("M1-06 two logs of 5 and 7 pages on the same day show 12 of 20 pages")
    func amountsAddUp() {
        let history = HabitHistory(rules: readHabit(start: monday), logs: [
            LogEntry(day: monday, kind: .amount, amount: 5),
            LogEntry(day: monday, kind: .amount, amount: 7),
        ])
        let progress = history.progress(on: monday)
        #expect(progress.total == 12)
        #expect(progress.state == .partial) // 12 is at least 50% of 20
        #expect(progress.fraction(measure: reading) == 0.6)
    }

    @Test("Measured: below the partial minimum is in progress, and fails once closed")
    func belowPartial() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, tracking: .measured(reading))
        let progress = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .amount, amount: 5)])
        #expect(progress.state == .inProgress)
        #expect(progress.outcome == .failed)
        #expect(progress.openOutcome == nil)
    }

    @Test("LOG-04 a negative correcting log lowers the total")
    func correction() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, tracking: .measured(reading))
        let progress = ProgressCalculator.progress(version: version, logs: [
            LogEntry(day: monday, kind: .amount, amount: 20),
            LogEntry(day: monday, kind: .amount, amount: -4),
        ])
        #expect(progress.total == 16)
        #expect(progress.state == .partial)
    }

    @Test("Amounts allow one decimal place (FP4)")
    func decimals() {
        let litres = Measure(unitSingular: "litre", unitPlural: "litres", target: 1.5, step: 0.25)
        #expect(litres.step == 0.3) // rounded to one decimal place
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, tracking: .measured(litres))
        let progress = ProgressCalculator.progress(version: version, logs: [
            LogEntry(day: monday, kind: .amount, amount: 0.1),
            LogEntry(day: monday, kind: .amount, amount: 0.2),
            LogEntry(day: monday, kind: .amount, amount: 1.2),
        ])
        #expect(progress.state == .complete)
        #expect(Amount.plainText(12) == "12")
        #expect(Amount.plainText(1.5) == "1.5")
        #expect(Amount.plainText(-0.5) == "-0.5")
        #expect(litres.unit(for: 1) == "litre")
        #expect(litres.unit(for: 1.5) == "litres")
    }

    @Test("OUT-03 single tap completes logs the amount still needed")
    func amountStillNeeded() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, tracking: .measured(reading))
        let progress = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .amount, amount: 12)])
        #expect(ProgressCalculator.amountStillNeeded(measure: reading, progress: progress) == 8)
    }

    @Test("Simple habit with several slots: some done is partial, all done is complete")
    func slots() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, times: [t(8, 0), t(20, 0)])
        let one = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .slotDone, slot: t(8, 0))])
        #expect(one.state == .partial)
        #expect(one.nextUndoneSlot(in: version.slots) == .some(t(20, 0)))
        let both = ProgressCalculator.progress(version: version, logs: [
            LogEntry(day: monday, kind: .slotDone, slot: t(8, 0)),
            LogEntry(day: monday, kind: .slotDone, slot: t(20, 0)),
        ])
        #expect(both.state == .complete)
    }

    @Test("SYN-02 the same slot marked done twice counts once")
    func duplicatesCollapse() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, times: [t(8, 0), t(20, 0)])
        let progress = ProgressCalculator.progress(version: version, logs: [
            LogEntry(day: monday, kind: .slotDone, slot: t(8, 0)),
            LogEntry(day: monday, kind: .slotDone, slot: t(8, 0)),
        ])
        #expect(progress.state == .partial)
        #expect(progress.doneSlots.count == 1)
    }

    @Test("A note on its own doesn't change progress (LOG-06)")
    func noteOnly() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay)
        let progress = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .noteOnly, note: "Felt good")])
        #expect(progress.state == .toDo)
    }

    @Test("M1-09 a day can be logged up to 7 days back, but not 8, and never in the future")
    func loggingWindow() {
        #expect(LoggingWindow.canLog(monday, today: monday))
        #expect(LoggingWindow.canLog(monday.adding(days: -7), today: monday))
        #expect(!LoggingWindow.canLog(monday.adding(days: -8), today: monday))
        #expect(!LoggingWindow.canLog(monday.adding(days: 1), today: monday))
    }
}

/// Editing habits with history (spec 3.7).
@Suite("Editing with history (EDT-01 to EDT-03)")
struct EditHistoryTests {
    let start = d(2026, 12, 1)
    let today = d(2026, 12, 21)

    func raised(_ rules: HabitRules, to target: Double) -> HabitRules {
        var rules = rules
        var version = rules.currentVersion(today: today)
        version.tracking = .measured(Measure(unitSingular: "page", unitPlural: "pages", target: target))
        rules.apply(version, today: today)
        return rules
    }

    @Test("M1-10 changing the target from 20 to 30 pages leaves yesterday's 20-page day complete")
    func targetChangeKeepsHistory() {
        let rules = raised(readHabit(start: start), to: 30)
        let yesterday = today.adding(days: -1)
        let history = HabitHistory(rules: rules, logs: [
            LogEntry(day: yesterday, kind: .amount, amount: 20),
            LogEntry(day: today, kind: .amount, amount: 20),
        ])
        #expect(history.progress(on: yesterday).state == .complete)
        // EDT-02: today is judged by the new version, so 20 of 30 is back to partial.
        #expect(history.progress(on: today).state == .partial)
        #expect(rules.versions.count == 2)
        #expect(rules.versions[1].effectiveFrom == today)
    }

    @Test("EDT-01 editing twice on the same day keeps one version for today")
    func sameDayEditsReplace() {
        let rules = raised(raised(readHabit(start: start), to: 30), to: 40)
        #expect(rules.versions.count == 2)
        #expect(rules.version(on: today).tracking.measure?.target == 40)
        #expect(rules.version(on: today.adding(days: -1)).tracking.measure?.target == 20)
    }

    @Test("EDT-01 saving with no rule changes adds no version")
    func noChangeNoVersion() {
        var rules = readHabit(start: start)
        rules.apply(rules.currentVersion(today: today), today: today)
        #expect(rules.versions.count == 1)
    }

    @Test("A habit that hasn't started yet replaces its first version")
    func futureHabit() {
        let later = today.adding(days: 10)
        var rules = readHabit(start: later)
        var version = rules.currentVersion(today: today)
        version.frequency = .weekdays
        rules.apply(version, today: today)
        #expect(rules.versions.count == 1)
        #expect(rules.versions[0].frequency == .weekdays)
    }

    @Test("Schedule changes apply from today: past days keep the old schedule")
    func scheduleChange() {
        var rules = HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: .everyDay)])
        var version = rules.currentVersion(today: today)
        version.frequency = .everyNDays(2)
        rules.apply(version, today: today)
        #expect(rules.isDue(on: today.adding(days: -1))) // still every day in the past
        #expect(rules.isDue(on: today)) // every 2 days counts from today
        #expect(!rules.isDue(on: today.adding(days: 1)))
        #expect(rules.isDue(on: today.adding(days: 2)))
    }

    @Test("EDT-03 measured to simple keeps old logs, judged by the old target")
    func measuredToSimple() {
        var rules = readHabit(start: start)
        var version = rules.currentVersion(today: today)
        version.tracking = .simple
        rules.apply(version, today: today)
        let yesterday = today.adding(days: -1)
        let history = HabitHistory(rules: rules, logs: [
            LogEntry(day: yesterday, kind: .amount, amount: 10),
            LogEntry(day: today, kind: .slotDone),
        ])
        #expect(history.progress(on: yesterday).state == .partial)
        #expect(history.progress(on: today).state == .complete)
    }

    @Test("Streaks use each day's own version, and extra logs on not-due days never count (DV-13)")
    func streaksAcrossVersions() {
        let monday = d(2026, 12, 14)
        let rules = HabitRules(start: monday, versions: [HabitVersion(effectiveFrom: monday, frequency: .weekdays)])
        var logs = (0..<5).map { LogEntry(day: monday.adding(days: $0), kind: .slotDone) }
        logs.append(LogEntry(day: monday.adding(days: 5), kind: .slotDone)) // Saturday, not due
        let history = HabitHistory(rules: rules, logs: logs)
        let streaks = history.streaks(today: d(2026, 12, 21)) // the next Monday, still open
        #expect(streaks.currentPerfect == 5)
        #expect(history.streakUnit(today: d(2026, 12, 21)) == .occurrences)
    }
}

/// Day view planning (spec 4.4).
@Suite("Day plan (DV-02, DV-03, DV-09, DV-12)")
struct DayPlanTests {
    let monday = d(2026, 12, 21)

    func habit(_ frequency: Frequency, times: [WallClockTime] = [], order: Int, start: LocalDay? = nil, active: Bool = true) -> PlannedHabit {
        let start = start ?? d(2026, 12, 1)
        return PlannedHabit(
            id: UUID(),
            sortOrder: order,
            rules: HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: frequency, times: times)]),
            isActive: active
        )
    }

    @Test("M1-03 a Weekdays 07:00 habit is on the timeline Monday to Friday, not at the weekend")
    func weekdaysOnTimeline() {
        let habits = [habit(.weekdays, times: [t(7, 0)], order: 0)]
        for offset in 0..<5 {
            let plan = DayPlanner.plan(day: monday.adding(days: offset), today: monday.adding(days: offset), habits: habits)
            #expect(plan.timed == [TimedGroup(time: t(7, 0), habitIDs: [habits[0].id])])
        }
        for offset in 5..<7 {
            let plan = DayPlanner.plan(day: monday.adding(days: offset), today: monday.adding(days: offset), habits: habits)
            #expect(plan.timed.isEmpty)
            #expect(plan.notDue == [habits[0].id]) // DV-12, today only
        }
    }

    @Test("DV-03 habits at the same time are stacked in sort order; several times appear once each")
    func stacking() {
        let a = habit(.everyDay, times: [t(7, 0), t(21, 0)], order: 1)
        let b = habit(.everyDay, times: [t(7, 0)], order: 0)
        let c = habit(.everyDay, order: 2)
        let plan = DayPlanner.plan(day: monday, today: monday, habits: [a, b, c])
        #expect(plan.timed == [TimedGroup(time: t(7, 0), habitIDs: [b.id, a.id]), TimedGroup(time: t(21, 0), habitIDs: [a.id])])
        #expect(plan.anyTime == [c.id])
        #expect(plan.due == [b.id, a.id, c.id])
    }

    @Test("A 01:00 habit comes last with a 03:00 day boundary")
    func boundaryOrder() {
        let late = habit(.everyDay, times: [t(1, 0)], order: 0)
        let early = habit(.everyDay, times: [t(7, 0)], order: 1)
        let plan = DayPlanner.plan(day: monday, today: monday, habits: [late, early], dayStart: t(3, 0))
        #expect(plan.timed.map(\.time) == [t(7, 0), t(1, 0)])
    }

    @Test("DV-09 past days show only the habits that were due, with no Not due list")
    func pastDays() {
        let weekend = habit(.weekends, order: 0)
        let plan = DayPlanner.plan(day: monday.adding(days: -3), today: monday, habits: [weekend]) // Friday
        #expect(plan.due.isEmpty)
        #expect(plan.notDue.isEmpty)
    }

    @Test("ADD-01 a habit starting in the future appears nowhere; archived habits leave today")
    func futureAndArchived() {
        let future = habit(.everyDay, order: 0, start: monday.adding(days: 14))
        let archived = habit(.everyDay, order: 1, active: false)
        let plan = DayPlanner.plan(day: monday, today: monday, habits: [future, archived])
        #expect(plan.due.isEmpty)
        #expect(plan.notDue.isEmpty)
        // But an archived habit's past days still show it.
        let past = DayPlanner.plan(day: monday.adding(days: -1), today: monday, habits: [archived])
        #expect(past.due == [archived.id])
    }
}

@Suite("Timeline layout (DV-03, DV-11)")
struct TimelineTests {
    @Test("DV-11 gaps of 2 hours or more are squeezed into quiet hours, with the now line inside")
    func quietHours() {
        let items = TimelineLayout.layout(times: [t(7, 0), t(8, 0), t(12, 0)], dayStart: .midnight, now: t(10, 0))
        #expect(items == [
            .quiet(key: 0, hours: 7, containsNow: false),
            .group(t(7, 0)),
            .gap(minutes: 60),
            .group(t(8, 0)),
            .quiet(key: 480, hours: 4, containsNow: true),
            .group(t(12, 0)),
            .quiet(key: 720, hours: 12, containsNow: false),
        ])
    }

    @Test("DV-11 an opened quiet stretch keeps its text, above a gap with the now line at its place")
    func expanded() {
        let items = TimelineLayout.layout(times: [t(8, 0), t(12, 0)], dayStart: .midnight, now: t(10, 0), expanded: [480])
        #expect(items[2...5] == [.openQuiet(key: 480, hours: 4), .gap(minutes: 120), .now(t(10, 0)), .gap(minutes: 120)])
    }

    @Test("M4-65 the last quiet hours of the day keep their text when they are opened")
    func lastStretchOpened() {
        let closed = TimelineLayout.layout(times: [t(21, 45)], dayStart: .midnight, now: t(14, 0))
        #expect(closed.last == .quiet(key: 1_305, hours: 2, containsNow: false))
        let opened = TimelineLayout.layout(times: [t(21, 45)], dayStart: .midnight, now: t(14, 0), expanded: [1_305])
        #expect(opened.suffix(2) == [.openQuiet(key: 1_305, hours: 2), .gap(minutes: 135)])
    }

    @Test("Habits less than 30 minutes apart each keep their own place")
    func close() {
        let items = TimelineLayout.layout(times: [t(7, 0), t(7, 10)], dayStart: .midnight, now: nil)
        #expect(items[1...3] == [.group(t(7, 0)), .gap(minutes: 10), .group(t(7, 10))])
    }
}

@Suite("Row gestures (spec 4.4)")
struct RowCommandTests {
    let monday = d(2026, 12, 21)

    @Test("Simple: tap marks the row's slot, and tapping again undoes it (M1-04)")
    func simpleToggle() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, times: [t(7, 0)])
        let empty = ProgressCalculator.progress(version: version, logs: [])
        #expect(RowCommands.command(for: .tap, version: version, progress: empty, slot: .some(t(7, 0)), tap: .smart, swipe: .complete, canUndoCompletion: false) == .markSlot(t(7, 0)))
        let done = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .slotDone, slot: t(7, 0))])
        #expect(RowCommands.command(for: .tap, version: version, progress: done, slot: .some(t(7, 0)), tap: .smart, swipe: .complete, canUndoCompletion: false) == .unmarkSlot(t(7, 0)))
        // M1-07 swipe right completes by default.
        #expect(RowCommands.command(for: .swipeRight, version: version, progress: empty, slot: .some(t(7, 0)), tap: .smart, swipe: .complete, canUndoCompletion: false) == .markSlot(t(7, 0)))
    }

    @Test("Whole-habit rows mark the next undone slot, then undo the last")
    func wholeHabit() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, times: [t(8, 0), t(20, 0)])
        let one = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .slotDone, slot: t(8, 0))])
        #expect(RowCommands.command(for: .tap, version: version, progress: one, slot: nil, tap: .smart, swipe: .complete, canUndoCompletion: false) == .markSlot(t(20, 0)))
        let both = ProgressCalculator.progress(version: version, logs: [
            LogEntry(day: monday, kind: .slotDone, slot: t(8, 0)),
            LogEntry(day: monday, kind: .slotDone, slot: t(20, 0)),
        ])
        #expect(RowCommands.command(for: .tap, version: version, progress: both, slot: nil, tap: .smart, swipe: .complete, canUndoCompletion: false) == .unmarkSlot(t(20, 0)))
    }

    @Test("Measured: smart tap opens the log screen (M1-05); swipe logs the amount needed")
    func measured() {
        let version = HabitVersion(effectiveFrom: monday, frequency: .everyDay, tracking: .measured(reading))
        let progress = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .amount, amount: 5)])
        #expect(RowCommands.command(for: .tap, version: version, progress: progress, slot: .some(nil), tap: .smart, swipe: .complete, canUndoCompletion: false) == .openLog)
        #expect(RowCommands.command(for: .swipeRight, version: version, progress: progress, slot: .some(nil), tap: .smart, swipe: .complete, canUndoCompletion: false) == .logRemaining(15))
        #expect(RowCommands.command(for: .tap, version: version, progress: progress, slot: .some(nil), tap: .alwaysComplete, swipe: .complete, canUndoCompletion: false) == .logRemaining(15))
        #expect(RowCommands.command(for: .swipeRight, version: version, progress: progress, slot: .some(nil), tap: .smart, swipe: .openLog, canUndoCompletion: false) == .openLog)

        let complete = ProgressCalculator.progress(version: version, logs: [LogEntry(day: monday, kind: .markComplete, amount: 20)])
        #expect(RowCommands.command(for: .tap, version: version, progress: complete, slot: .some(nil), tap: .alwaysComplete, swipe: .complete, canUndoCompletion: true) == .undoCompletion)
        #expect(RowCommands.command(for: .swipeRight, version: version, progress: complete, slot: .some(nil), tap: .smart, swipe: .complete, canUndoCompletion: true) == .none)
    }
}

@Suite("Schedule rules as RRULE text (SCH-06)")
struct RRuleTests {
    @Test("Presets round-trip through RRULE text")
    func roundTrip() {
        let frequencies: [Frequency] = [.everyDay, .weekdays, .weekends, .weekly(on: [.monday, .thursday]), .everyNDays(3), .monthly(onDay: 31)]
        for frequency in frequencies {
            #expect(RRule.frequency(from: RRule.text(for: frequency)) == frequency)
        }
        #expect(RRule.text(for: .weekdays) == "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")
        #expect(RRule.text(for: .everyNDays(2)) == "FREQ=DAILY;INTERVAL=2")
        #expect(RRule.frequency(from: "FREQ=YEARLY") == nil)
    }

    @Test("Frequencies map back to their preset")
    func presets() {
        #expect(SchedulePreset(.weekdays) == .weekdays)
        #expect(SchedulePreset(.weekly(on: [.monday])) == .weeklyOnDays)
        #expect(SchedulePreset(.everyNDays(2)) == .everyNDays)
        #expect(SchedulePreset(.monthly(onDay: 3)) == .monthly)
    }
}
