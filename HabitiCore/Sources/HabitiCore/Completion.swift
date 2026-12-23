/// The periods of the Get Completion action (SC-04).
public enum CompletionPeriod: Sendable, Hashable {
    case today, yesterday
    case thisWeek, lastWeek, last7Days
    case thisMonth, lastMonth, last30Days
    case last90Days, thisYear, allTime
    case custom(from: LocalDay, to: LocalDay)

    /// The days covered, up to today. Nil for custom dates that haven't come yet.
    ///
    /// - Parameter firstDay: The first day of any history, for All time.
    public func range(today: LocalDay, weekStart: WeekStart, firstDay: LocalDay?) -> ClosedRange<LocalDay>? {
        switch self {
        case .today: return today...today
        case .yesterday:
            let day = today.adding(days: -1)
            return day...day
        case .thisWeek: return weekStart.startOfWeek(containing: today)...today
        case .lastWeek:
            let last = weekStart.startOfWeek(containing: today).adding(days: -1)
            return last.adding(days: -6)...last
        case .thisMonth: return Self.startOfMonth(today)...today
        case .lastMonth:
            let last = Self.startOfMonth(today).adding(days: -1)
            return Self.startOfMonth(last)...last
        case .last7Days: return StatisticsTimeframe.last7Days.range(today: today, firstDay: firstDay)
        case .last30Days: return StatisticsTimeframe.last30Days.range(today: today, firstDay: firstDay)
        case .last90Days: return StatisticsTimeframe.last90Days.range(today: today, firstDay: firstDay)
        case .thisYear: return StatisticsTimeframe.thisYear.range(today: today, firstDay: firstDay)
        case .allTime: return StatisticsTimeframe.allTime.range(today: today, firstDay: firstDay)
        case .custom(let from, let to):
            guard min(from, to) <= today else { return nil }
            return min(from, to)...min(max(from, to), today)
        }
    }

    private static func startOfMonth(_ day: LocalDay) -> LocalDay {
        LocalDay(year: day.year, month: day.month, day: 1)!
    }
}

/// How many habits were done out of those due in a period (SC-05).
public struct Completion: Sendable, Hashable {
    public var completed: Int
    public var due: Int

    public init(completed: Int, due: Int) {
        self.completed = completed
        self.due = due
    }

    /// From 0 to 100, or nil when nothing was due. It rounds halves to the even number, as the percentages
    /// on Statistics do.
    public var percentage: Int? {
        guard due > 0 else { return nil }
        let doubled = 200 * completed + due
        let rounded = doubled / (2 * due)
        return doubled % (2 * due) == 0 && rounded % 2 == 1 ? rounded - 1 : rounded
    }
}

extension Statistics {
    /// The completion for a period, matching what the app shows for it (SC-05): a single day counts like the
    /// line under the Day heading, "3 of 6 done", and a longer one like Completion on Statistics.
    public static func completion(of habits: [TrackedHabit], range: ClosedRange<LocalDay>, today: LocalDay) -> Completion {
        if range.lowerBound == range.upperBound {
            let day = Overviews.overview(of: range.lowerBound, today: today, habits: habits)
            return Completion(completed: day.doneCount, due: day.dueCount)
        }
        let total = habits.reduce(OutcomeCounts()) { $0 + counts(decided($1, today: today).all, in: range, today: today) }
        return Completion(completed: total.complete, due: total.total)
    }
}
