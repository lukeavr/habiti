import Foundation
import Testing
@testable import HabitiCore

// M3: day overviews, Statistics, Holiday mode, the day boundary, Habitify import and the matched
// accent (acceptance criteria M3-01, M3-05, M3-08, M3-09, M3-15 to M3-18 and M3-20 to M3-24).

private let monday = d(2026, 12, 21)
private let clock = DayClock(timeZone: TimeZone(identifier: "UTC")!)

private func tracked(
    _ frequency: Frequency = .everyDay,
    start: LocalDay,
    times: [WallClockTime] = [],
    tracking: Tracking = .simple,
    pauses: [ClosedRange<LocalDay>] = [],
    order: Int = 0,
    isActive: Bool = true,
    archivedOn: LocalDay? = nil,
    logs: [LogEntry] = []
) -> TrackedHabit {
    let rules = HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: frequency, times: times, tracking: tracking)], pauses: pauses)
    return TrackedHabit(id: UUID(), sortOrder: order, history: HabitHistory(rules: rules, logs: logs), isActive: isActive, archivedOn: archivedOn)
}

private func done(_ day: LocalDay, slot: WallClockTime? = nil, at hour: Int = 9, _ minute: Int = 0) -> LogEntry {
    LogEntry(day: day, kind: .slotDone, slot: slot, loggedAt: utc(day.year, day.month, day.day, hour, minute))
}

private let pages = Tracking.measured(Measure(unitSingular: "page", unitPlural: "pages", target: 20))

@Suite("Day overviews (PRF-01 to PRF-05, M3-01)")
struct OverviewTests {
    @Test("M3-01 the day score and its shading")
    func shading() {
        let start = monday.adding(days: -3)
        let habits = [
            tracked(start: start, logs: [done(start), done(start.adding(days: 1))]),
            tracked(start: start, tracking: pages, logs: [
                LogEntry(day: start, kind: .amount, amount: 20),
                LogEntry(day: start.adding(days: 1), kind: .amount, amount: 10),
                LogEntry(day: start.adding(days: 2), kind: .amount, amount: 10),
            ]),
        ]
        func overview(_ offset: Int) -> DayOverview { Overviews.overview(of: start.adding(days: offset), today: monday, habits: habits) }
        #expect(overview(0).shading == .all)
        #expect(overview(0).isPerfect)
        #expect(overview(1).score == 0.75)
        #expect(overview(1).shading == .most)
        #expect(overview(2).score == 0.25)
        #expect(overview(2).shading == .some)
        #expect(overview(2).doneCount == 0 && overview(2).dueCount == 2)
        // Today counts open occurrences as 0 (PRF-04); future days have nothing yet.
        #expect(overview(3).score == 0)
        #expect(overview(4).score == nil)
    }

    @Test("Quota habits are left out (PRF-05)")
    func quotas() {
        let habits = [tracked(.quota(times: 3, per: .week), start: monday.adding(days: -30))]
        #expect(Overviews.overview(of: monday.adding(days: -1), today: monday, habits: habits).score == nil)
    }

    @Test("An archived habit counts up to the day before it was archived (STA-05)")
    func archived() {
        let habit = tracked(start: monday.adding(days: -10), isActive: false, archivedOn: monday.adding(days: -5))
        #expect(habit.counts(on: monday.adding(days: -6), today: monday))
        #expect(!habit.counts(on: monday.adding(days: -5), today: monday))
        #expect(!habit.counts(on: monday, today: monday))
        let plan = PlannedHabit(id: habit.id, sortOrder: 0, rules: habit.history.rules, isActive: false, archivedOn: habit.archivedOn)
        #expect(DayPlanner.plan(day: monday.adding(days: -6), today: monday, habits: [plan]).due.count == 1)
        #expect(DayPlanner.plan(day: monday.adding(days: -4), today: monday, habits: [plan]).due.isEmpty)
    }

    @Test("Habit detail's heat map (HD-03)")
    func cells() {
        let start = monday.adding(days: -3)
        let habit = tracked(start: start, tracking: pages, logs: [
            LogEntry(day: start, kind: .amount, amount: 20),
            LogEntry(day: start.adding(days: 1), kind: .amount, amount: 10),
        ])
        #expect((-1...4).map { habit.cell(on: start.adding(days: $0), today: monday) } == [.notDue, .complete, .partial, .failed, .open, .notDue])
    }
}

@Suite("Statistics (spec 4.13)")
struct StatisticsTests {
    @Test("Timeframes and the period before (STA-01, STA-03)")
    func timeframes() {
        #expect(StatisticsTimeframe.last30Days.range(today: monday, firstDay: nil) == d(2026, 11, 22)...monday)
        #expect(StatisticsTimeframe.last30Days.previousRange(today: monday, firstDay: nil) == d(2026, 10, 23)...d(2026, 11, 21))
        #expect(StatisticsTimeframe.thisYear.range(today: monday, firstDay: nil).lowerBound == d(2026, 1, 1))
        #expect(StatisticsTimeframe.allTime.range(today: monday, firstDay: d(2025, 3, 1)).lowerBound == d(2025, 3, 1))
        #expect(StatisticsTimeframe.allTime.previousRange(today: monday, firstDay: nil) == nil)
        // A custom range can't run past today, and works with its ends swapped.
        #expect(StatisticsTimeframe.custom(from: d(2027, 1, 5), to: d(2026, 12, 1)).range(today: monday, firstDay: nil) == d(2026, 12, 1)...monday)
    }

    @Test("Completion % is complete ÷ closed, and partial doesn't count as complete")
    func completion() {
        let start = monday.adding(days: -4)
        let habit = tracked(start: start, tracking: pages, logs: [
            LogEntry(day: start, kind: .amount, amount: 20),
            LogEntry(day: start.adding(days: 1), kind: .amount, amount: 10),
        ])
        let statistics = Statistics.habit(habit, range: start...monday, today: monday, clock: clock)
        #expect(statistics.counts == OutcomeCounts(complete: 1, partial: 1, failed: 2))
        #expect(statistics.counts.completion == 0.25)
        #expect(statistics.longestGap == 2)
        #expect(statistics.averageAmount == 15)
    }

    @Test("M3-05 two weeks of data need two more")
    func weeksNeeded() {
        #expect(Statistics.weeksNeeded(start: monday.adding(days: -14), today: monday) == 2)
        #expect(Statistics.weeksNeeded(start: monday.adding(days: -7), today: monday) == 3)
        #expect(Statistics.weeksNeeded(start: monday.adding(days: -28), today: monday) == 0)
        #expect(Statistics.weeksNeeded(start: monday.adding(days: 3), today: monday) == 4)
    }

    @Test("On time means no later than an hour after the scheduled time")
    func onTime() {
        let start = monday.adding(days: -3)
        let habit = tracked(start: start, times: [t(7, 0)], logs: [
            done(start, slot: t(7, 0), at: 8, 0),
            done(start.adding(days: 1), slot: t(7, 0), at: 8, 1),
        ])
        #expect(Statistics.habit(habit, range: start...monday, today: monday, clock: clock).onTimeRate == 0.5)
        #expect(Statistics.habit(tracked(start: start, logs: [done(start)]), range: start...monday, today: monday, clock: clock).onTimeRate == nil)
    }

    @Test("Worst weekday, streak history and milestones")
    func patterns() {
        // Eight weeks, done every day except Saturdays.
        let start = monday.adding(days: -56)
        let logs = (start..<monday).filter { $0.weekday != .saturday }.map { done($0) }
        let statistics = Statistics.habit(tracked(start: start, logs: logs), range: start...monday, today: monday, clock: clock)
        #expect(statistics.worstWeekday == PatternExtreme(key: Weekday.saturday.rawValue, completion: 0))
        #expect(statistics.bestWeekday?.completion == 1)
        #expect(statistics.runs.map(\.length) == [5, 6, 6, 6, 6, 6, 6, 6, 1])
        #expect(statistics.milestones.isEmpty)
        #expect(statistics.timeOfDay == [.morning: 48])
    }

    @Test("The summary: perfect days, change, most consistent and needs attention")
    func summary() {
        let start = monday.adding(days: -40)
        let steady = tracked(start: start, order: 0, logs: (start..<monday).map { done($0) })
        // Done every day until two weeks ago, then never.
        let slipping = tracked(start: start, order: 1, logs: (start..<monday.adding(days: -13)).map { done($0) })
        let summary = Statistics.summary(habits: [slipping, steady], timeframe: .last7Days, today: monday, clock: clock)
        // Six closed days and today, still open: 6 of 12.
        #expect(summary.counts == OutcomeCounts(complete: 6, partial: 0, failed: 6))
        #expect(summary.activeHabits == 2)
        #expect(summary.habits.map(\.id) == [steady.id, slipping.id])
        #expect(summary.mostConsistent == steady.id)
        #expect(summary.needsAttention == [slipping.id])
        #expect(summary.perfectDays == 0)
        #expect(summary.overall.bestPerfect == 27)
        let all = Statistics.summary(habits: [slipping, steady], timeframe: .allTime, today: monday, clock: clock)
        #expect(all.perfectDays == 27)
        #expect(all.change == nil)
    }

    @Test("Card layout: hide, reorder and new cards (SED-01, SED-02)")
    func cards() {
        let cards = ["a", "b", "c", "d"]
        var layout = CardLayout()
        #expect(layout.arranged(cards) == cards)
        layout.setHidden("b", true, available: cards)
        #expect(layout.arranged(cards) == ["a", "c", "d", "b"])
        #expect(layout.visible(cards) == ["a", "c", "d"])
        layout.reorder(["d", "a", "c", "b"])
        #expect(layout.visible(cards) == ["d", "a", "c"])
        // A card added in a later version joins the end; one that is gone is left out.
        #expect(layout.visible(["a", "c", "d", "e"]) == ["d", "a", "c", "e"])
        layout.setHidden("b", false, available: cards)
        #expect(layout.visible(cards) == ["d", "a", "c", "b"])
    }
}

@Suite("Holiday mode and the day boundary")
struct HolidayAndBoundaryTests {
    @Test("M3-08 only Drink water stays due, with no reminders for the rest")
    func holiday() {
        let holiday = monday.adding(days: 1)...monday.adding(days: 7)
        let start = monday.adding(days: -10)
        let water = tracked(start: start, times: [t(9, 0)], order: 0)
        let meditate = tracked(start: start, times: [t(7, 0)], pauses: [holiday], order: 1)
        let planned = [water, meditate].map { PlannedHabit(id: $0.id, sortOrder: $0.sortOrder, rules: $0.history.rules) }
        for day in holiday {
            #expect(DayPlanner.plan(day: day, today: day, habits: planned).due == [water.id])
        }
        #expect(DayPlanner.plan(day: monday.adding(days: 8), today: monday.adding(days: 8), habits: planned).due.count == 2)

        let reminders = ReminderPlanner.plan(
            habits: [water, meditate].map { ReminderHabit(id: $0.id, sortOrder: $0.sortOrder, history: $0.history, reminderOn: true, isActive: true) },
            now: utc(2026, 12, 21, 12, 0),
            clock: clock,
            summaryTime: nil
        )
        let habits = Set(reminders.compactMap { reminder -> UUID? in
            if case .slot(let id, _, _) = reminder.kind { return id }
            return nil
        })
        #expect(habits == [water.id])
    }

    @Test("M3-09 with a day that ends at 03:00, 01:30 counts for the previous day")
    func boundary() {
        var boundaries = DayBoundaryHistory()
        boundaries.change(to: t(3, 0), today: monday)
        let clock = DayClock(timeZone: TimeZone(identifier: "UTC")!, boundaries: boundaries)
        // The change applies from tomorrow (DAY-02): 01:30 this morning stays today's.
        #expect(clock.habitDay(containing: utc(2026, 12, 21, 1, 30)) == monday)
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 1, 30)) == monday)
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 3, 0)) == d(2026, 12, 22))
    }
}

// MARK: - Habitify import

/// A made-up export with the same shape as a real one (IMP-28): semicolons, all three statuses, gaps,
/// min and rep units, a habit with no Completed days, and one whose status doesn't follow its amount.
private enum Sample {
    static let today = d(2026, 12, 21)
    static let header = ["Habit", "Date", "Total log", "Unit", "Status", "Habit ID"]

    static func rows() -> [[String]] {
        var rows: [[String]] = []
        func add(_ name: String, _ day: LocalDay, _ amount: String, _ unit: String, _ status: String, _ id: String) {
            rows.append([name, day.description, amount, unit, status, id])
        }
        // Brush: 2 minutes a day from 1 October. Habitify marks most of the days Failed.
        for day in d(2026, 10, 1)...d(2026, 12, 20) {
            if day == d(2026, 11, 25) { continue } // A gap: a missed day.
            let short = day == d(2026, 12, 18) || day == d(2026, 12, 19)
            add("Brush", day, short ? "1" : "2", "min", !short && day.day % 3 == 0 ? "Completed" : "Failed", "ID-BRUSH")
        }
        // Ferns: once on Mondays, Wednesdays and Fridays, with one skip.
        for day in d(2026, 10, 5)...d(2026, 12, 20) where [.monday, .wednesday, .friday].contains(day.weekday) {
            let skipped = day == d(2026, 12, 9)
            add("Ferns", day, skipped ? "0" : "1", "rep", skipped ? "Skipped" : "Completed", "ID-FERNS")
        }
        // Water: counted, but never Completed.
        for day in d(2026, 11, 1)...d(2026, 12, 20) {
            add("Drink Water", day, "\(3 + day.day % 3)", "rep", "Failed", "ID-WATER")
        }
        return rows
    }

    static func data(_ rows: [[String]] = rows(), header: [String] = header, separator: String = ";", bom: Bool = false, newline: String = "\n") -> Data {
        Data(((bom ? "\u{FEFF}" : "") + ([header] + rows).map { $0.joined(separator: separator) }.joined(separator: newline) + newline).utf8)
    }

    static func file() throws -> HabitifyFile { try HabitifyFile.read(data(), today: today) }

    static func habit(_ id: String) throws -> HabitifyHabit {
        try #require(try file().habits.first { $0.id == id })
    }

    /// The history a new habit has after importing with its suggestions.
    static func history(_ habit: HabitifyHabit, target: Double? = nil) -> HabitHistory {
        let suggestion = HabitifySuggestion(for: habit)
        let tracking: Tracking = suggestion.isMeasured
            ? .measured(Measure(unitSingular: suggestion.unitSingular, unitPlural: suggestion.unitPlural, target: target ?? suggestion.target ?? 1))
            : .simple
        let rules = HabitifyMerge.newRules(rows: habit.rows, frequency: suggestion.frequency, tracking: tracking, today: today, weekStart: .monday)
        return HabitHistory(rules: rules, logs: HabitifyMerge(adding: habit.rows, to: rules, today: today).entries)
    }
}

@Suite("Reading a Habitify export (IMP-07 to IMP-10)")
struct HabitifyFileTests {
    @Test("Habits, days and dates")
    func summary() throws {
        let file = try Sample.file()
        #expect(file.habits.map(\.name) == ["Brush", "Ferns", "Drink Water"])
        #expect(file.habits.map(\.rows.count) == [80, 33, 50])
        #expect(file.dayCount == 163)
        #expect(file.firstDay == d(2026, 10, 1))
        #expect(file.lastDay == d(2026, 12, 20))
        #expect(file.unreadableRows == 0 && file.duplicateRows == 0)
    }

    @Test("M3-20 separators, byte-order marks and line ends import identically")
    func formats() throws {
        let expected = try Sample.file()
        for separator in [";", ",", "\t"] {
            for bom in [false, true] {
                for newline in ["\n", "\r\n"] {
                    let file = try HabitifyFile.read(Sample.data(separator: separator, bom: bom, newline: newline), today: Sample.today)
                    #expect(file == expected)
                }
            }
        }
    }

    @Test("M3-20 a quoted name can hold the separator and quotes, and columns can be in any order")
    func quotes() throws {
        let text = "habit id;Extra;Status;DATE;Unit;Total Log;Habit\nA;x;completed;2026-12-01;rep;1;\"Read; \"\"a lot\"\"\"\n"
        let file = try HabitifyFile.read(Data(text.utf8), today: Sample.today)
        #expect(file.habits == [HabitifyHabit(id: "A", name: "Read; \"a lot\"", unit: "rep", rows: [HabitifyRow(day: d(2026, 12, 1), amount: 1, status: .completed)])])
    }

    @Test("M3-17 a file that isn't a Habitify export is refused")
    func refused() {
        for text in ["", "Name,Date\nRead,2026-12-01\n", "Habit;Date;Total log;Unit;Status\nRead;2026-12-01;1;rep;Completed\n"] {
            #expect(throws: HabitifyFile.ReadError.notHabitify) { try HabitifyFile.read(Data(text.utf8), today: Sample.today) }
        }
    }

    @Test("IMP-08 and IMP-09: unreadable rows, decimals, duplicates and renamed habits")
    func rows() throws {
        let file = try HabitifyFile.read(Sample.data([
            ["Old name", "2026-12-01", "1,5", "min", "Completed", "A"],
            ["New name", "2026-12-03", "2.25", "min", "FAILED", "A"],
            ["Old name", "2026-12-01", "3", "min", "Completed", "A"], // A duplicate: the later row wins.
            ["Old name", "2026-12-22", "1", "min", "Completed", "A"], // After today.
            ["Old name", "2026-02-30", "1", "min", "Completed", "A"],
            ["Old name", "2026-12-02", "-1", "min", "Completed", "A"],
            ["Old name", "2026-12-02", "nan", "min", "Completed", "A"],
            ["Old name", "2026-12-02", "1", "min", "Unknown", "A"],
            ["Old name", "2026-12-02", "1", "min", "Completed", ""],
            ["Old name", "2026-12-02"],
        ]), today: Sample.today)
        #expect(file.unreadableRows == 7)
        #expect(file.duplicateRows == 1)
        #expect(file.habits.count == 1)
        #expect(file.habits[0].name == "New name")
        #expect(file.habits[0].rows.map(\.amount) == [3, 2.3])
    }
}

@Suite("Turning Habitify habits into Habiti habits (IMP-12 to IMP-23)")
struct HabitifyImportTests {
    @Test("Suggested units, tracking, targets and schedules")
    func suggestions() throws {
        let brush = HabitifySuggestion(for: try Sample.habit("ID-BRUSH"))
        #expect(brush.isMeasured && brush.unitPlural == "minutes" && brush.target == 2 && brush.frequency == .everyDay)
        let ferns = HabitifySuggestion(for: try Sample.habit("ID-FERNS"))
        #expect(!ferns.isMeasured && ferns.frequency == .weekly(on: [.monday, .wednesday, .friday]))
        // M3-21: no Completed days, so no suggested target.
        let water = HabitifySuggestion(for: try Sample.habit("ID-WATER"))
        #expect(water.isMeasured && water.unitSingular == "time" && water.target == nil)
    }

    @Test("IMP-13 the most common amount, with ties to the smaller one")
    func target() {
        func rows(_ amounts: [Double], from start: LocalDay) -> [HabitifyRow] {
            amounts.enumerated().map { HabitifyRow(day: start.adding(days: $0.offset), amount: $0.element, status: .completed) }
        }
        #expect(HabitifySuggestion.target(rows([20, 30, 30, 20, 10], from: monday)) == 20)
        // Amounts from more than 90 days before the last row only count when nothing newer does.
        #expect(HabitifySuggestion.target(rows([5, 5, 5], from: monday) + rows([8], from: monday.adding(days: 200))) == 8)
    }

    @Test("IMP-15 a varied pattern gives times a week, and a short history every day")
    func quota() {
        // 1, 2, 5 and 5 days in the last four weeks: the median, 3.5, rounds up to 4.
        let last = d(2026, 12, 16)
        let offsets = [0, 1, 2, 3, 5, 7, 8, 10, 11, 12, 15, 19, 27]
        let rows = offsets.sorted(by: >).map { HabitifyRow(day: last.adding(days: -$0), amount: 1, status: .failed) }
        #expect(HabitifySuggestion.frequency(rows) == .quota(times: 4, per: .week))
        #expect(HabitifySuggestion.frequency(Array(rows.suffix(5))) == .everyDay)
    }

    @Test("M3-22 days are judged by amount against target, and gaps count as failed")
    func judging() throws {
        let history = Sample.history(try Sample.habit("ID-BRUSH"))
        // Marked Failed by Habitify, but 2 minutes reach the target.
        #expect(history.progress(on: d(2026, 10, 1)).state == .complete)
        // 18 and 19 December logged 1 of 2 minutes.
        #expect(history.progress(on: d(2026, 12, 18)).outcome == .partial)
        // No row on 25 November: failed.
        #expect(history.rules.isDue(on: d(2026, 11, 25)))
        #expect(history.progress(on: d(2026, 11, 25)).outcome == .failed)
        let streaks = history.streaks(today: Sample.today)
        #expect(streaks.bestPerfect == 55) // 1 October to 24 November.
        #expect(streaks.currentPerfect == 1) // 20 December.
        #expect(streaks.currentPartial == 25) // 26 November to 20 December.
    }

    @Test("M3-22 a skipped day is not due, so it neither grows nor breaks a streak")
    func skipped() throws {
        let history = Sample.history(try Sample.habit("ID-FERNS"))
        #expect(!history.rules.isDue(on: d(2026, 12, 9)))
        #expect(history.streaks(today: Sample.today).currentPerfect == 32)
        #expect(history.streaks(today: Sample.today).bestPerfect == 32)
    }

    @Test("IMP-22 a row for today stays an ordinary log")
    func todayRow() {
        let rows = [HabitifyRow(day: monday.adding(days: -1), amount: 1, status: .completed), HabitifyRow(day: monday, amount: 1, status: .completed)]
        let rules = HabitifyMerge.newRules(rows: rows, frequency: .everyDay, tracking: .simple, today: monday, weekStart: .monday)
        #expect(HabitifyMerge(adding: rows, to: rules, today: monday).entries.map(\.kind) == [.imported, .slotDone])
    }

    @Test("M3-16 and M3-24: the same file adds nothing, and a later one adds only its new days")
    func again() throws {
        let ferns = try Sample.habit("ID-FERNS")
        let history = Sample.history(ferns)
        let imported = Set(history.logsByDay.keys)
        let same = HabitifyMerge(adding: ferns.rows, to: history.rules, importedDays: imported, today: Sample.today)
        #expect(same.entries.isEmpty && same.newStart == nil)

        let newDays = (0..<5).map { HabitifyRow(day: Sample.today.adding(days: $0), amount: 1, status: .completed) }
        let later = HabitifyMerge(adding: ferns.rows + newDays, to: history.rules, importedDays: imported, today: Sample.today.adding(days: 5))
        #expect(later.entries.map(\.day) == newDays.map(\.day))
        #expect(later.newStart == nil)
        // Habiti's own record wins from its first log onwards (IMP-25).
        let own = HabitifyMerge(adding: ferns.rows + newDays, to: history.rules, importedDays: imported, firstOwnLog: Sample.today.adding(days: 2), today: Sample.today.adding(days: 5))
        #expect(own.entries.count == 2)
    }

    @Test("M3-23 history added to an existing habit leaves its own days unchanged")
    func merge() throws {
        let water = try Sample.habit("ID-WATER")
        let start = d(2026, 12, 15)
        let glasses = Tracking.measured(Measure(unitSingular: "glass", unitPlural: "glasses", target: 4))
        // Every 2 days, counted from the start: moving the start back must not shift the days.
        let rules = HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: .everyNDays(2), tracking: glasses)])
        let ownLogs = [LogEntry(day: start, kind: .amount, amount: 4)]
        #expect(HabitifyMatch(suggestion: HabitifySuggestion(for: water), existing: rules, today: Sample.today) == .canAdd(unitDiffers: true))

        let merge = HabitifyMerge(adding: water.rows, to: rules, firstOwnLog: start, ownStart: start, today: Sample.today)
        #expect(merge.entries.count == 44) // 1 November to 14 December.
        #expect(merge.newStart == d(2026, 11, 1))
        let merged = merge.rules(from: rules)
        for day in start...Sample.today.adding(days: 30) {
            #expect(merged.isDue(on: day) == rules.isDue(on: day))
        }
        let history = HabitHistory(rules: merged, logs: merge.entries + ownLogs)
        #expect(history.progress(on: start).state == .complete)
        #expect(history.progress(on: d(2026, 11, 1)).state == .complete) // 4 glasses.
        #expect(HabitifyMatch.sameName("Drink Water", "drink  water"))
    }

    @Test("IMP-19 habits that can't be combined say why")
    func mismatch() throws {
        let water = HabitifySuggestion(for: try Sample.habit("ID-WATER"))
        let simple = HabitRules(start: monday, versions: [HabitVersion(effectiveFrom: monday, frequency: .everyDay)])
        #expect(HabitifyMatch(suggestion: water, existing: simple, today: monday) == .differentTracking(existingIsMeasured: false))
        var ending = simple
        ending.end = .afterOccurrences(10)
        #expect(HabitifyMatch(suggestion: water, existing: ending, today: monday) == .endsAfterCount)
    }

    @Test("A 50,000-row file reads quickly (IMP-11)", .timeLimit(.minutes(1)))
    func large() throws {
        var rows: [[String]] = []
        for habit in 0..<50 {
            for offset in 0..<1_000 {
                rows.append(["Habit \(habit)", Sample.today.adding(days: -offset).description, "1", "rep", "Completed", "ID-\(habit)"])
            }
        }
        #expect(try HabitifyFile.read(Sample.data(rows), today: Sample.today).dayCount == 50_000)
    }
}

@Suite("Accent colour matched to the background (4.18.1, M3-18)")
struct AccentMatchTests {
    private func image(_ colors: [(RGBColor, Int)]) -> [RGBColor] {
        colors.flatMap { Array(repeating: $0.0, count: $0.1) }
    }

    @Test("The common, colourful part wins, and stands out in both modes")
    func matches() throws {
        let grey = RGBColor(red: 0.8, green: 0.8, blue: 0.8)
        let orange = RGBColor(red: 0.95, green: 0.55, blue: 0.2)
        let blue = RGBColor(red: 0.1, green: 0.3, blue: 0.9)
        let pixels = image([(grey, 2_400), (orange, 1_500), (blue, 196)])
        for level in FrostLevel.allCases {
            let frost = FrostPlan(pixels: pixels, width: 64, level: level)
            let accent = try #require(AccentMatcher.accent(pixels: pixels, frost: frost))
            #expect(accent.light.contrast(with: frost.lightCard) >= AccentMatcher.minimumContrast)
            #expect(accent.dark.contrast(with: frost.darkCard) >= AccentMatcher.minimumContrast)
            #expect(AccentPreset.nearest(to: accent.light) == .orange)
        }
    }

    @Test("An almost grey image gives no match, so Graphite is used")
    func grey() {
        let pixels = image([(RGBColor(red: 0.5, green: 0.5, blue: 0.51), 4_000), (RGBColor(red: 0.2, green: 0.21, blue: 0.2), 96)])
        #expect(AccentMatcher.accent(pixels: pixels, frost: FrostPlan(pixels: pixels, width: 64, level: .standard)) == nil)
    }

    @Test("Each preset is nearest to itself")
    func nearest() {
        for preset in AccentPreset.allCases {
            #expect(AccentPreset.nearest(to: preset.reference) == preset)
        }
    }

    @Test("The tint keeps text readable over black, white and strong colours")
    func frost() {
        for color in [RGBColor.black, .white, RGBColor(red: 0.9, green: 0.1, blue: 0.1), RGBColor(red: 0, green: 0, blue: 0.6)] {
            for level in FrostLevel.allCases {
                let plan = FrostPlan(pixels: image([(color, 4_096)]), width: 64, level: level)
                let light = RGBColor.white.over(color, opacity: plan.lightTint)
                let dark = RGBColor.black.over(color, opacity: plan.darkTint)
                #expect(RGBColor.black.contrast(with: light) >= 4.5)
                #expect(RGBColor.white.contrast(with: dark) >= 4.5)
            }
        }
    }
}

@Suite("CSV export (spec 9.5)")
struct CSVExportTests {
    @Test("Fields are quoted when needed")
    func quoting() {
        let text = CSVExport.text(header: ["Name", "Note"], rows: [["Read", "a, \"b\"\r\nc"], ["Café", ""]])
        #expect(text == "\u{FEFF}Name,Note\r\nRead,\"a, \"\"b\"\"\r\nc\"\r\nCafé,\r\n")
    }
}
