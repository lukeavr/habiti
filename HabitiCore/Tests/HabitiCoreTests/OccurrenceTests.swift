import Foundation
import Testing
@testable import HabitiCore

/// OCC-01 to OCC-04 for the simple presets (functional spec sections 3.2 and 4.11, M0-02).
@Suite("Occurrences (OCC-01 to OCC-04)")
struct OccurrenceTests {
    // Monday 1 March 2027.
    let start = d(2027, 3, 1)

    // MARK: Presets

    @Test("Every day is due every day from the start")
    func everyDay() {
        let schedule = Schedule(frequency: .everyDay, start: start)
        #expect(dueDays(schedule, start, d(2027, 3, 7)).count == 7)
    }

    @Test("Weekdays are due Monday to Friday, not Saturday or Sunday (M1-03)")
    func weekdays() {
        let schedule = Schedule(frequency: .weekdays, start: start)
        let due = dueDays(schedule, start, d(2027, 3, 14))
        #expect(due == [1, 2, 3, 4, 5, 8, 9, 10, 11, 12].map { d(2027, 3, $0) })
        #expect(!schedule.isDue(on: d(2027, 3, 6))) // Saturday
        #expect(!schedule.isDue(on: d(2027, 3, 7))) // Sunday
    }

    @Test("Weekends are due on Saturday and Sunday only")
    func weekends() {
        let schedule = Schedule(frequency: .weekends, start: start)
        #expect(dueDays(schedule, start, d(2027, 3, 14)) == [6, 7, 13, 14].map { d(2027, 3, $0) })
    }

    @Test("Weekly on chosen days")
    func weeklyOnChosenDays() {
        let schedule = Schedule(frequency: .weekly(on: [.monday, .thursday]), start: start)
        #expect(dueDays(schedule, start, d(2027, 3, 14)) == [1, 4, 8, 11].map { d(2027, 3, $0) })
    }

    @Test("Every N days counts from the start date, across month ends")
    func everyNDays() {
        let schedule = Schedule(frequency: .everyNDays(3), start: d(2027, 2, 25))
        #expect(dueDays(schedule, d(2027, 2, 25), d(2027, 3, 10)) ==
            [d(2027, 2, 25), d(2027, 2, 28), d(2027, 3, 3), d(2027, 3, 6), d(2027, 3, 9)])
    }

    @Test("Every 2 days is unaffected by leap days")
    func everyNDaysOverLeapDay() {
        let schedule = Schedule(frequency: .everyNDays(2), start: d(2028, 2, 27))
        #expect(dueDays(schedule, d(2028, 2, 27), d(2028, 3, 4)) ==
            [d(2028, 2, 27), d(2028, 2, 29), d(2028, 3, 2), d(2028, 3, 4)])
    }

    @Test("Monthly on a date")
    func monthly() {
        let schedule = Schedule(frequency: .monthly(onDay: 15), start: d(2027, 1, 1))
        #expect(dueDays(schedule, d(2027, 1, 1), d(2027, 4, 30)) ==
            [d(2027, 1, 15), d(2027, 2, 15), d(2027, 3, 15), d(2027, 4, 15)])
    }

    // MARK: OCC-01 Not-due days

    @Test("OCC-01 no occurrences before the start date")
    func nothingBeforeStart() {
        let schedule = Schedule(frequency: .everyDay, start: start)
        #expect(!schedule.isDue(on: d(2027, 2, 28)))
        #expect(dueDays(schedule, d(2027, 2, 20), d(2027, 3, 2)) == [d(2027, 3, 1), d(2027, 3, 2)])
    }

    @Test("OCC-01 no occurrences after the end date")
    func nothingAfterEnd() {
        let schedule = Schedule(frequency: .everyDay, start: start, end: .onDate(d(2027, 3, 3)))
        #expect(dueDays(schedule, start, d(2027, 3, 10)) == [1, 2, 3].map { d(2027, 3, $0) })
        #expect(schedule.endedOn == d(2027, 3, 4))
    }

    @Test("OCC-01 no occurrences during a pause or Holiday mode")
    func nothingDuringPause() {
        let schedule = Schedule(
            frequency: .everyDay,
            start: start,
            pauses: [d(2027, 3, 3)...d(2027, 3, 5)]
        )
        #expect(dueDays(schedule, start, d(2027, 3, 7)) == [1, 2, 6, 7].map { d(2027, 3, $0) })
    }

    @Test("OCC-01 no occurrences on days a cycle rests")
    func nothingWhileCycleRests() {
        let schedule = Schedule(
            frequency: .everyDay,
            start: start,
            cycle: Cycle(on: CalendarSpan(2, .days), off: CalendarSpan(1, .days))
        )
        #expect(dueDays(schedule, start, d(2027, 3, 9)) == [1, 2, 4, 5, 7, 8].map { d(2027, 3, $0) })
    }

    // MARK: OCC-02 Ends after N times

    @Test("OCC-02 'Ends after 10 times' on weekdays from Mon 1 Mar ends on Fri 12 Mar")
    func endsAfterNTimes() {
        let schedule = Schedule(frequency: .weekdays, start: start, end: .afterOccurrences(10))
        #expect(schedule.lastDay == d(2027, 3, 12))
        #expect(schedule.lastDay?.weekday == .friday)
        #expect(dueDays(schedule, start, d(2027, 3, 31)).count == 10)
        #expect(!schedule.isDue(on: d(2027, 3, 15)))
        #expect(schedule.endedOn == d(2027, 3, 13))
    }

    @Test("OCC-02 the end date is known in advance for every preset")
    func endDatesForPresets() {
        #expect(Schedule(frequency: .everyDay, start: start, end: .afterOccurrences(1)).lastDay == start)
        #expect(Schedule(frequency: .everyNDays(7), start: start, end: .afterOccurrences(3)).lastDay == d(2027, 3, 15))
        #expect(Schedule(frequency: .monthly(onDay: 31), start: start, end: .afterOccurrences(2)).lastDay == d(2027, 4, 30))
        #expect(Schedule(frequency: .everyDay, start: start).lastDay == nil)
    }

    // MARK: OCC-03 Month ends

    @Test("OCC-03 monthly on the 31st falls on the last day of shorter months")
    func monthlyOn31st() {
        let schedule = Schedule(frequency: .monthly(onDay: 31), start: d(2027, 1, 1))
        #expect(dueDays(schedule, d(2027, 1, 1), d(2027, 6, 30)) ==
            [d(2027, 1, 31), d(2027, 2, 28), d(2027, 3, 31), d(2027, 4, 30), d(2027, 5, 31), d(2027, 6, 30)])
    }

    @Test("OCC-03 monthly on the 29th or 30th in February, with and without a leap year")
    func monthlyInFebruary() {
        let on29 = Schedule(frequency: .monthly(onDay: 29), start: d(2027, 1, 1))
        #expect(on29.isDue(on: d(2027, 2, 28)))
        #expect(on29.isDue(on: d(2028, 2, 29)))
        #expect(!on29.isDue(on: d(2028, 2, 28)))
        let on30 = Schedule(frequency: .monthly(onDay: 30), start: d(2027, 1, 1))
        #expect(on30.isDue(on: d(2028, 2, 29)))
        #expect(on30.isDue(on: d(2028, 3, 30)))
        #expect(!on30.isDue(on: d(2028, 3, 31)))
    }

    @Test("OCC-03 a short month is due exactly once")
    func monthlyDueOncePerMonth() {
        let schedule = Schedule(frequency: .monthly(onDay: 31), start: d(2027, 1, 1))
        for month in 1...12 {
            let first = d(2027, month, 1)
            let last = d(2027, month, LocalDay.daysIn(month: month, year: 2027))
            #expect(dueDays(schedule, first, last).count == 1)
        }
    }

    // MARK: OCC-04 Cycles with mixed units

    @Test("OCC-04 '3 weeks on, 1 month off' counts calendar units from the start date")
    func mixedUnitCycle() {
        let schedule = Schedule(
            frequency: .everyDay,
            start: start, // Mon 1 March 2027
            cycle: Cycle(on: CalendarSpan(3, .weeks), off: CalendarSpan(1, .months))
        )
        // On: 1 to 21 March. Off: 22 March to 21 April. On again from 22 April for 3 weeks.
        #expect(schedule.isDue(on: d(2027, 3, 1)))
        #expect(schedule.isDue(on: d(2027, 3, 21)))
        #expect(!schedule.isDue(on: d(2027, 3, 22)))
        #expect(!schedule.isDue(on: d(2027, 4, 21)))
        #expect(schedule.isDue(on: d(2027, 4, 22)))
        #expect(schedule.isDue(on: d(2027, 5, 12)))
        #expect(!schedule.isDue(on: d(2027, 5, 13)))
        #expect(dueDays(schedule, start, d(2027, 5, 31)).count == 42)
    }

    @Test("OCC-04 a cycle combines with a weekly preset")
    func cycleWithWeekdays() {
        let schedule = Schedule(
            frequency: .weekdays,
            start: start,
            cycle: Cycle(on: CalendarSpan(1, .weeks), off: CalendarSpan(1, .weeks))
        )
        #expect(dueDays(schedule, start, d(2027, 3, 21)) ==
            [1, 2, 3, 4, 5, 15, 16, 17, 18, 19].map { d(2027, 3, $0) })
    }

    @Test("OCC-04 a cycle in months from the 31st clamps month ends")
    func monthCycleFromMonthEnd() {
        let schedule = Schedule(
            frequency: .everyDay,
            start: d(2027, 1, 31),
            cycle: Cycle(on: CalendarSpan(1, .months), off: CalendarSpan(1, .months))
        )
        // On 31 Jan to 27 Feb (31 Jan + 1 month = 28 Feb), off 28 Feb to 27 Mar.
        #expect(schedule.isDue(on: d(2027, 2, 27)))
        #expect(!schedule.isDue(on: d(2027, 2, 28)))
        #expect(!schedule.isDue(on: d(2027, 3, 27)))
        #expect(schedule.isDue(on: d(2027, 3, 28)))
    }
}
