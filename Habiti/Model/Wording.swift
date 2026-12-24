import Foundation
import HabitiCore

/// Text built from habit data. Plural rules live in the String Catalog (ACC-05).
enum Wording {
    /// An amount with one decimal place at most, without ".0" when whole (FP4), in the device's
    /// number format.
    static func amount(_ value: Double) -> String {
        Amount.rounded(value).formatted(.number.precision(.fractionLength(0...1)))
    }

    /// "12 of 20 pages" (DV-04, LOG-01).
    static func progress(total: Double, measure: Measure) -> String {
        let unit = measure.unit(for: measure.target)
        return String(localized: "\(amount(total)) of \(amount(measure.target)) \(unit)")
    }

    /// "of 20 pages", under the big number on the log screen (LOG-01).
    static func ofTarget(_ measure: Measure) -> String {
        String(localized: "of \(amount(measure.target)) \(measure.unit(for: measure.target))")
    }

    /// "1 minute" or "2.5 minutes".
    static func quantity(_ value: Double, measure: Measure) -> String {
        "\(amount(value)) \(measure.unit(for: value))"
    }

    /// "Teeth: 1 minute added", on the undo toast (DV-15).
    static func tapAdded(_ value: Double, measure: Measure, habit name: String) -> String {
        String(localized: "\(name): \(quantity(value, measure: measure)) added")
    }

    /// What a tap does for a measured habit, in Settings › Logging › Taps by habit (SET-05).
    static func tap(_ tap: TapBehaviour?, amount value: Double?, measure: Measure) -> String {
        switch tap {
        case nil: return String(localized: "App default")
        case .smart: return String(localized: "Opens the log screen")
        case .alwaysComplete: return String(localized: "Always completes")
        case .addAmount: return String(localized: "Adds \(quantity(measure.tapAmount(value), measure: measure))")
        }
    }

    /// The streak shown on a row: "12 days" (DV-04, STK-05).
    static func streak(_ count: Int, unit: StreakUnit) -> String {
        switch unit {
        case .days: return String(localized: "\(count) days")
        case .weeks: return String(localized: "\(count) weeks")
        case .months: return String(localized: "\(count) months")
        case .occurrences: return String(localized: "\(count) in a row")
        }
    }

    /// The heading on Day view and its date lines: "Tue, 22 Dec" (DV-01, DV-06).
    static func dayHeading(_ day: LocalDay) -> String {
        // The weekday and the date are formatted apart, so the comma is there in every region.
        String(localized: "\(shortWeekdayName(day.weekday)), \(day.date.formatted(.dateTime.day().month(.abbreviated)))")
    }

    /// "Monday 21 December". VoiceOver reads this in place of the short dates in Day view.
    static func dayTitle(_ day: LocalDay) -> String {
        day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// A short date: "Mon 4 Jan".
    static func shortDate(_ day: LocalDay) -> String {
        String(localized: "\(shortWeekdayName(day.weekday)) \(day.date.formatted(.dateTime.day().month(.abbreviated)))")
    }

    static func weekdayName(_ weekday: Weekday) -> String {
        var calendar = Calendar.current
        calendar.locale = .current
        return calendar.weekdaySymbols[weekday.rawValue - 1]
    }

    static func shortWeekdayName(_ weekday: Weekday) -> String {
        Calendar.current.shortWeekdaySymbols[weekday.rawValue - 1]
    }

    /// "M" for Monday, above and below calendars.
    static func weekdayLetter(_ weekday: Weekday) -> String {
        Calendar.current.veryShortStandaloneWeekdaySymbols[weekday.rawValue - 1]
    }

    /// "Tuesday, 3 of 4 habits done" (WK-02).
    static func dayCallout(_ overview: DayOverview) -> String {
        let weekday = weekdayName(overview.day.weekday)
        guard overview.dueCount > 0 else { return String(localized: "\(weekday), nothing due") }
        return String(localized: "\(weekday), \(overview.doneCount) of \(overview.dueCount) habits done")
    }

    /// "Tuesday 15 December, 3 of 4 habits done", for VoiceOver (ACC-02).
    static func dayLabel(_ overview: DayOverview) -> String {
        let day = dayTitle(overview.day)
        guard overview.dueCount > 0 else { return String(localized: "\(day), nothing due") }
        return String(localized: "\(day), \(overview.doneCount) of \(overview.dueCount) habits done")
    }

    /// "14 – 20 December", in the device's format (WK-01).
    static func dayRange(_ days: ClosedRange<LocalDay>) -> String {
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = days.lowerBound.year == LocalDay(date: .now).year ? "dMMMM" : "dMMMMyyyy"
        return formatter.string(from: days.lowerBound.date, to: days.upperBound.date)
    }

    /// "18 May to 20 Dec 2026".
    static func longRange(_ first: LocalDay, _ last: LocalDay) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let start = first.year == last.year ? first.date.formatted(style) : first.date.formatted(style.year())
        return String(localized: "\(start) to \(last.date.formatted(style.year()))")
    }

    /// "86%".
    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "Today, 25%", the name of a percentage trigger (SET-06).
    static func todayReached(_ percentage: Int) -> String {
        String(localized: "Today, \(percent(Double(percentage) / 100))")
    }

    /// "2 more weeks of data needed." (STA-04, M3-05).
    static func weeksNeeded(_ count: Int) -> String {
        String(localized: "\(count) more weeks of data needed.")
    }

    static func timeframe(_ timeframe: StatisticsTimeframe) -> String {
        switch timeframe {
        case .last7Days: return String(localized: "Last 7 days")
        case .last30Days: return String(localized: "Last 30 days")
        case .last90Days: return String(localized: "Last 90 days")
        case .thisYear: return String(localized: "This year")
        case .allTime: return String(localized: "All time")
        case .custom(let from, let to): return longRange(min(from, to), max(from, to))
        }
    }

    /// "Today" or "Last 7 days", in what Get Completion says (SC-04).
    static func completionPeriod(_ period: CompletionPeriod, range: ClosedRange<LocalDay>) -> String {
        switch period {
        case .today: return String(localized: "Today")
        case .yesterday: return String(localized: "Yesterday")
        case .thisWeek: return String(localized: "This week")
        case .lastWeek: return String(localized: "Last week")
        case .last7Days: return String(localized: "Last 7 days")
        case .thisMonth: return String(localized: "This month")
        case .lastMonth: return String(localized: "Last month")
        case .last30Days: return String(localized: "Last 30 days")
        case .last90Days: return String(localized: "Last 90 days")
        case .thisYear: return String(localized: "This year")
        case .allTime: return String(localized: "All time")
        case .custom:
            return range.lowerBound == range.upperBound ? dayHeading(range.lowerBound) : longRange(range.lowerBound, range.upperBound)
        }
    }

    static func timeOfDay(_ time: TimeOfDay) -> String {
        switch time {
        case .morning: return String(localized: "Morning")
        case .afternoon: return String(localized: "Afternoon")
        case .evening: return String(localized: "Evening")
        case .night: return String(localized: "Night")
        }
    }

    /// The days a week of the month covers, for best and worst week.
    static func weekOfMonth(_ week: Int) -> String {
        switch week {
        case 1: return String(localized: "1st to 7th")
        case 2: return String(localized: "8th to 14th")
        case 3: return String(localized: "15th to 21st")
        case 4: return String(localized: "22nd to 28th")
        default: return String(localized: "29th to 31st")
        }
    }

    static func monthName(_ month: Int) -> String {
        Calendar.current.standaloneMonthSymbols[month - 1]
    }

    /// Weekdays in the order of the week start (DAY-05).
    static var orderedWeekdays: [Weekday] {
        let first = HabitCalendar.weekStart.rawValue
        return (0..<7).map { Weekday(rawValue: (first - 1 + $0) % 7 + 1)! }
    }

    /// A plain-English summary of a schedule, such as "Every 2 days, for 3 weeks, then rest
    /// 1 month." (spec 4.10, SCH-03).
    static func schedule(_ frequency: Frequency, cycle: Cycle? = nil) -> String {
        let base = baseRule(frequency)
        guard let cycle else { return base }
        return String(localized: "\(base), for \(span(cycle.on)), then rest \(span(cycle.off))")
    }

    private static func baseRule(_ frequency: Frequency) -> String {
        switch frequency {
        case .everyDay:
            return String(localized: "Every day")
        case .weekly(let days):
            if days == Weekday.workdays { return String(localized: "Weekdays") }
            if days == Weekday.weekend { return String(localized: "Weekends") }
            if days.count == 7 { return String(localized: "Every day") }
            return String(localized: "Every \(dayNames(days))")
        case .everyNDays(let n):
            return n <= 1 ? String(localized: "Every day") : String(localized: "Every \(n) days")
        case .monthly(let day):
            return String(localized: "Monthly on day \(day)")
        case .everyNWeeks(let n, let days):
            return String(localized: "Every \(n) weeks on \(dayNames(days))")
        case .everyNMonths(let n, let day):
            return String(localized: "Every \(n) months on day \(day)")
        case .yearly(let n, let month, let day):
            let date = monthDayName(month: month, day: day)
            return n <= 1 ? String(localized: "Every year on \(date)") : String(localized: "Every \(n) years on \(date)")
        case .quota(let times, .week):
            return String(localized: "\(times) times a week")
        case .quota(let times, .month):
            return String(localized: "\(times) times a month")
        case .afterCompletion(let after):
            return String(localized: "\(span(after)) after the last completion")
        case .pattern(let length, let days):
            let list = days.sorted().map { String($0) }.formatted(.list(type: .and))
            return String(localized: "Days \(list) of every \(length) days")
        }
    }

    /// "3 weeks", "1 month" and so on.
    static func span(_ span: CalendarSpan) -> String {
        switch span.unit {
        case .days: return String(localized: "\(span.count) days")
        case .weeks: return String(localized: "\(span.count) weeks")
        case .months: return String(localized: "\(span.count) months")
        }
    }

    private static func dayNames(_ days: Set<Weekday>) -> String {
        orderedWeekdays.filter(days.contains).map(shortWeekdayName).formatted(.list(type: .and))
    }

    /// "29 February", in the device's format.
    static func monthDayName(month: Int, day: Int) -> String {
        let date = LocalDay(year: 2028, month: month, day: min(day, LocalDay.daysIn(month: month, year: 2028)))!.date
        return date.formatted(.dateTime.day().month(.wide))
    }

    /// Period progress for a quota habit: "1 of 3 this week" (DV-02, M2-03).
    static func quota(_ progress: QuotaProgress) -> String {
        switch progress.per {
        case .week: return String(localized: "\(progress.doneCount) of \(progress.times) this week")
        case .month: return String(localized: "\(progress.doneCount) of \(progress.times) this month")
        }
    }

    /// "Paused until 3 Jan", or "Paused" for a pause with no end date (PAU-02).
    static func paused(until end: LocalDay?) -> String {
        guard let end, end != .distantFuture else { return String(localized: "Paused") }
        let date = end.date.formatted(.dateTime.day().month(.abbreviated))
        return String(localized: "Paused until \(date)")
    }

    /// The line under the count of a milestone: "of Meditate!" (MIL-01).
    static func milestoneHabit(_ name: String) -> String {
        String(localized: "of \(name)!")
    }

    /// The messages of the milestone celebration, which shows one at random (MIL-08).
    static var milestoneCheers: [String] {
        [
            String(localized: "You're crushing it!"),
            String(localized: "Look how far you've come!"),
            String(localized: "Nothing can stop you now!"),
            String(localized: "You're on a roll!"),
            String(localized: "That's real dedication!"),
            String(localized: "You make it look easy!"),
            String(localized: "Showing up pays off!"),
            String(localized: "What a streak!"),
            String(localized: "Be proud of this one!"),
            String(localized: "You're unstoppable!"),
            String(localized: "Brilliant work, keep going!"),
            String(localized: "One day at a time, and here you are!"),
        ]
    }

    /// The last line of the perfect day celebration.
    static func habitsDone(_ count: Int) -> String {
        count == 1 ? String(localized: "1 habit done") : String(localized: "\(count) habits done")
    }

    /// The unit word under the big number in the celebration: "days" (spec Figure 6).
    static func streakUnitWord(_ value: Int, unit: StreakUnit) -> String {
        switch unit {
        case .days: return String(localized: "\(value) days").replacingOccurrences(of: "\(value) ", with: "")
        case .weeks: return String(localized: "\(value) weeks").replacingOccurrences(of: "\(value) ", with: "")
        case .months: return String(localized: "\(value) months").replacingOccurrences(of: "\(value) ", with: "")
        case .occurrences: return String(localized: "in a row")
        }
    }

    /// "Every day · 07:00 · simple"-style summary for a version.
    static func summary(_ version: HabitVersion) -> String {
        let times = version.isAnyTime
            ? String(localized: "Any time")
            : version.times.map(\.formatted).formatted(.list(type: .and))
        return [schedule(version.frequency, cycle: version.cycle), times].joined(separator: " · ")
    }
}
