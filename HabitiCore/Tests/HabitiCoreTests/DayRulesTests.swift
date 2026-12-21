import Foundation
import Testing
@testable import HabitiCore

/// DAY-01 to DAY-05 (functional spec section 3.1).
@Suite("Days and time (DAY-01 to DAY-05)")
struct DayRulesTests {
    // MARK: DAY-01 Day boundary

    @Test("DAY-01 midnight boundary: the day is the calendar date")
    func midnightBoundary() {
        let clock = DayClock(timeZone: london)
        // Winter, so London is on UTC.
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 0, 0)) == d(2026, 12, 22))
        #expect(clock.habitDay(containing: utc(2026, 12, 21, 23, 59)) == d(2026, 12, 21))
    }

    @Test("DAY-01 with a 03:00 boundary, 01:30 on Tuesday counts for Monday")
    func lateBoundary() {
        let clock = DayClock(timeZone: london, boundaries: DayBoundaryHistory(initial: t(3, 0)))
        // Tuesday 22 December 2026, 01:30.
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 1, 30)) == d(2026, 12, 21))
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 2, 59)) == d(2026, 12, 21))
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 3, 0)) == d(2026, 12, 22))
    }

    @Test("DAY-01 uses local time, not UTC")
    func boundaryIsLocal() {
        let clock = DayClock(timeZone: tokyo) // UTC+9
        // 20:00 UTC on 21 December is 05:00 on 22 December in Tokyo.
        #expect(clock.habitDay(containing: utc(2026, 12, 21, 20, 0)) == d(2026, 12, 22))
        // Summer in London: 23:30 UTC is 00:30 the next day.
        #expect(DayClock(timeZone: london).habitDay(containing: utc(2026, 7, 1, 23, 30)) == d(2026, 7, 2))
    }

    // MARK: DAY-02 Changing the boundary

    @Test("DAY-02 a boundary change applies from the next day; past days keep theirs")
    func boundaryChangeAppliesFromTomorrow() {
        var history = DayBoundaryHistory()
        // On Monday 21 December the user moves the boundary to 03:00.
        history.change(to: t(3, 0), today: d(2026, 12, 21))
        #expect(history.boundary(startingDay: d(2026, 12, 21)) == .midnight)
        #expect(history.boundary(startingDay: d(2026, 12, 22)) == t(3, 0))

        let clock = DayClock(timeZone: london, boundaries: history)
        // Monday itself still started at midnight.
        #expect(clock.habitDay(containing: utc(2026, 12, 21, 0, 30)) == d(2026, 12, 21))
        // Monday now runs until 03:00 on Tuesday.
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 2, 0)) == d(2026, 12, 21))
        #expect(clock.habitDay(containing: utc(2026, 12, 22, 3, 0)) == d(2026, 12, 22))
        // Later days use the new boundary.
        #expect(clock.habitDay(containing: utc(2026, 12, 30, 1, 0)) == d(2026, 12, 29))
    }

    @Test("DAY-02 changing twice on the same day keeps only the latest")
    func repeatedChangeSameDay() {
        var history = DayBoundaryHistory()
        history.change(to: t(3, 0), today: d(2026, 12, 21))
        history.change(to: t(4, 0), today: d(2026, 12, 21))
        #expect(history.changes.count == 1)
        #expect(history.boundary(startingDay: d(2026, 12, 22)) == t(4, 0))
    }

    // MARK: DAY-03 Floating times

    @Test("DAY-03 a 07:00 habit is due at 07:00 local time wherever the device is")
    func floatingTimes() {
        let day = d(2026, 12, 21)
        #expect(DayClock(timeZone: london).instant(of: t(7, 0), on: day) == utc(2026, 12, 21, 7, 0))
        #expect(DayClock(timeZone: newYork).instant(of: t(7, 0), on: day) == utc(2026, 12, 21, 12, 0))
        #expect(DayClock(timeZone: tokyo).instant(of: t(7, 0), on: day) == utc(2026, 12, 20, 22, 0))
    }

    @Test("DAY-03 the current time zone decides what today is when travelling")
    func travellingChangesToday() {
        let instant = utc(2026, 12, 21, 23, 0)
        #expect(DayClock(timeZone: london).habitDay(containing: instant) == d(2026, 12, 21))
        #expect(DayClock(timeZone: tokyo).habitDay(containing: instant) == d(2026, 12, 22))
        #expect(DayClock(timeZone: newYork).habitDay(containing: instant) == d(2026, 12, 21))
    }

    // MARK: DAY-04 Daylight saving

    @Test("DAY-04 a time skipped when the clocks go forward fires at the first valid minute after")
    func springForwardGap() {
        // UK clocks go forward at 01:00 GMT on Sunday 29 March 2026, straight to 02:00 BST.
        let clock = DayClock(timeZone: london)
        let fired = clock.instant(of: t(1, 30), on: d(2026, 3, 29))
        #expect(fired == utc(2026, 3, 29, 1, 0)) // 02:00 BST
        #expect(clock.wallClock(at: fired).time == t(2, 0))
        // Times either side are unaffected.
        #expect(clock.instant(of: t(0, 59), on: d(2026, 3, 29)) == utc(2026, 3, 29, 0, 59))
        #expect(clock.instant(of: t(2, 0), on: d(2026, 3, 29)) == utc(2026, 3, 29, 1, 0))
        #expect(clock.instant(of: t(7, 0), on: d(2026, 3, 29)) == utc(2026, 3, 29, 6, 0))
    }

    @Test("DAY-04 a time repeated when the clocks go back fires once, the first time")
    func fallBackRepeat() {
        // UK clocks go back at 02:00 BST (01:00 GMT) on Sunday 25 October 2026, so 01:30 happens twice.
        let clock = DayClock(timeZone: london)
        #expect(clock.instant(of: t(1, 30), on: d(2026, 10, 25)) == utc(2026, 10, 25, 0, 30))
        #expect(clock.instant(of: t(7, 0), on: d(2026, 10, 25)) == utc(2026, 10, 25, 7, 0))
    }

    @Test("DAY-04 US daylight saving: 02:30 skipped in March, 01:30 repeated in November")
    func usDaylightSaving() {
        let clock = DayClock(timeZone: newYork)
        // 8 March 2026: 02:00 EST jumps to 03:00 EDT (07:00 UTC).
        #expect(clock.instant(of: t(2, 30), on: d(2026, 3, 8)) == utc(2026, 3, 8, 7, 0))
        // 1 November 2026: 02:00 EDT falls back to 01:00 EST; first 01:30 is EDT (05:30 UTC).
        #expect(clock.instant(of: t(1, 30), on: d(2026, 11, 1)) == utc(2026, 11, 1, 5, 30))
    }

    @Test("DAY-04 days on which the clocks change still belong to one Habiti day each")
    func dstDaysHaveCorrectLength() {
        let clock = DayClock(timeZone: london)
        // The 23-hour day: 23:59 BST on 29 March is still 29 March.
        #expect(clock.habitDay(containing: utc(2026, 3, 29, 22, 59)) == d(2026, 3, 29))
        #expect(clock.habitDay(containing: utc(2026, 3, 29, 23, 0)) == d(2026, 3, 30))
        // The 25-hour day: 23:59 GMT on 25 October is still 25 October.
        #expect(clock.habitDay(containing: utc(2026, 10, 25, 23, 59)) == d(2026, 10, 25))
        #expect(clock.habitDay(containing: utc(2026, 10, 24, 23, 0)) == d(2026, 10, 25))
    }

    // MARK: DAY-05 Week start

    @Test("DAY-05 the week starts on Monday in the UK and Sunday in the US by default")
    func regionalWeekStart() {
        #expect(WeekStart.region(Locale(identifier: "en_GB")).firstWeekday == .monday)
        #expect(WeekStart.region(Locale(identifier: "en_US")).firstWeekday == .sunday)
    }

    @Test("DAY-05 the week containing a day follows the week start setting")
    func weekContainingDay() {
        let thursday = d(2026, 12, 24)
        #expect(WeekStart.fixed(.monday).startOfWeek(containing: thursday) == d(2026, 12, 21))
        #expect(WeekStart.fixed(.sunday).startOfWeek(containing: thursday) == d(2026, 12, 20))
        #expect(WeekStart.fixed(.saturday).startOfWeek(containing: thursday) == d(2026, 12, 19))
        // A day that is itself the week start begins its own week.
        #expect(WeekStart.fixed(.monday).startOfWeek(containing: d(2026, 12, 21)) == d(2026, 12, 21))
        // A Sunday belongs to the previous week when weeks start on Monday.
        #expect(WeekStart.fixed(.monday).startOfWeek(containing: d(2026, 12, 27)) == d(2026, 12, 21))
        // Weeks cross year ends.
        let week = WeekStart.fixed(.monday).week(containing: d(2027, 1, 1))
        #expect(week.first == d(2026, 12, 28))
        #expect(week.last == d(2027, 1, 3))
        #expect(week.count == 7)
    }
}
