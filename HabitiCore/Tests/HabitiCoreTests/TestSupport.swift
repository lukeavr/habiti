import Foundation
@testable import HabitiCore

/// Shorthand for a day in tests: d(2026, 12, 21).
func d(_ year: Int, _ month: Int, _ day: Int) -> LocalDay {
    LocalDay(year: year, month: month, day: day)!
}

/// Shorthand for a floating time in tests: t(7, 30).
func t(_ hour: Int, _ minute: Int) -> WallClockTime {
    WallClockTime(hour: hour, minute: minute)!
}

/// An instant given in UTC, so tests don't depend on the machine's time zone.
func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    let seconds = d(year, month, day).daysSinceEpoch * 86_400 + hour * 3_600 + minute * 60
    return Date(timeIntervalSince1970: TimeInterval(seconds))
}

let london = TimeZone(identifier: "Europe/London")!
let newYork = TimeZone(identifier: "America/New_York")!
let tokyo = TimeZone(identifier: "Asia/Tokyo")!

/// All due days of a schedule in a range, for compact assertions.
func dueDays(_ schedule: Schedule, _ first: LocalDay, _ last: LocalDay) -> [LocalDay] {
    schedule.occurrences(from: first, through: last)
}
