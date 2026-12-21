import Foundation
import Testing
@testable import HabitiCore

@Suite("LocalDay and WallClockTime")
struct LocalDayTests {
    @Test func epochAndRoundTrip() {
        #expect(d(1970, 1, 1).daysSinceEpoch == 0)
        #expect(d(1969, 12, 31).daysSinceEpoch == -1)
        for count in stride(from: -800_000, through: 800_000, by: 997) {
            #expect(LocalDay(daysSinceEpoch: count).daysSinceEpoch == count)
        }
    }

    @Test func weekdays() {
        #expect(d(1970, 1, 1).weekday == .thursday)
        #expect(d(2026, 12, 21).weekday == .monday)
        #expect(d(2026, 12, 25).weekday == .friday)
        #expect(d(2028, 2, 29).weekday == .tuesday)
        #expect(d(1969, 12, 28).weekday == .sunday)
    }

    @Test func invalidDatesAreRejected() {
        #expect(LocalDay(year: 2026, month: 2, day: 29) == nil)
        #expect(LocalDay(year: 2028, month: 2, day: 29) != nil)
        #expect(LocalDay(year: 2100, month: 2, day: 29) == nil) // not a leap year
        #expect(LocalDay(year: 2000, month: 2, day: 29) != nil) // a leap year
        #expect(LocalDay(year: 2026, month: 4, day: 31) == nil)
        #expect(LocalDay(year: 2026, month: 13, day: 1) == nil)
        #expect(WallClockTime(hour: 24, minute: 0) == nil)
    }

    @Test func dayArithmeticAcrossMonthAndYearEnds() {
        #expect(d(2026, 12, 31).adding(days: 1) == d(2027, 1, 1))
        #expect(d(2028, 2, 28).adding(days: 1) == d(2028, 2, 29))
        #expect(d(2027, 2, 28).adding(days: 1) == d(2027, 3, 1))
        #expect(d(2026, 1, 1).days(until: d(2027, 1, 1)) == 365)
        #expect(d(2028, 1, 1).days(until: d(2029, 1, 1)) == 366)
    }

    @Test func monthArithmeticClampsToMonthEnd() {
        #expect(d(2026, 1, 31).adding(months: 1) == d(2026, 2, 28))
        #expect(d(2028, 1, 31).adding(months: 1) == d(2028, 2, 29))
        #expect(d(2026, 11, 15).adding(months: 3) == d(2027, 2, 15))
        #expect(d(2026, 3, 31).adding(months: -1) == d(2026, 2, 28))
        #expect(d(2026, 1, 10).adding(months: -1) == d(2025, 12, 10))
    }

    @Test func descriptionIsISO() {
        #expect(d(2026, 3, 7).description == "2026-03-07")
        #expect(t(7, 5).description == "07:05")
    }
}
