import Foundation

/// The timeframe picked at the top of Statistics (STA-01).
public enum StatisticsTimeframe: Sendable, Hashable, Codable {
    case last7Days
    case last30Days
    case last90Days
    case thisYear
    case allTime
    case custom(from: LocalDay, to: LocalDay)

    /// The days covered, ending today at the latest. `firstDay` is the first day of any history,
    /// for All time.
    public func range(today: LocalDay, firstDay: LocalDay?) -> ClosedRange<LocalDay> {
        switch self {
        case .last7Days: return today.adding(days: -6)...today
        case .last30Days: return today.adding(days: -29)...today
        case .last90Days: return today.adding(days: -89)...today
        case .thisYear: return LocalDay(year: today.year, month: 1, day: 1)!...today
        case .allTime: return min(firstDay ?? today, today)...today
        case .custom(let from, let to):
            let last = min(max(from, to), today)
            return min(min(from, to), last)...last
        }
    }

    /// The same length of time just before (STA-03), or nil for All time, which has nothing before.
    public func previousRange(today: LocalDay, firstDay: LocalDay?) -> ClosedRange<LocalDay>? {
        if case .allTime = self { return nil }
        let current = range(today: today, firstDay: firstDay)
        let length = current.lowerBound.days(until: current.upperBound) + 1
        return current.lowerBound.adding(days: -length)...current.lowerBound.adding(days: -1)
    }
}

/// When completions are logged (spec 4.13, Time-of-day pattern).
public enum TimeOfDay: Int, Sendable, Hashable, CaseIterable, Codable {
    case morning, afternoon, evening, night

    public init(_ time: WallClockTime) {
        switch time.hour {
        case ..<12: self = .morning
        case ..<17: self = .afternoon
        case ..<21: self = .evening
        default: self = .night
        }
    }
}

/// Complete, partial and failed occurrences. An occurrence that is still open counts once it is
/// complete, so today's work shows straight away and never lowers the percentage before the day ends.
public struct OutcomeCounts: Sendable, Hashable {
    public var complete = 0
    public var partial = 0
    public var failed = 0

    public init(complete: Int = 0, partial: Int = 0, failed: Int = 0) {
        self.complete = complete
        self.partial = partial
        self.failed = failed
    }

    public var total: Int { complete + partial + failed }
    /// Complete ÷ closed occurrences. Partial doesn't count as complete. Nil with no occurrences.
    public var completion: Double? { total == 0 ? nil : Double(complete) / Double(total) }

    mutating func add(_ outcome: Outcome) {
        switch outcome {
        case .complete: complete += 1
        case .partial: partial += 1
        case .failed: failed += 1
        }
    }

    static func + (a: OutcomeCounts, b: OutcomeCounts) -> OutcomeCounts {
        OutcomeCounts(complete: a.complete + b.complete, partial: a.partial + b.partial, failed: a.failed + b.failed)
    }
}

/// A run of consecutive complete occurrences, for streak history (HD-04).
public struct StreakRun: Sendable, Hashable {
    public var first: LocalDay
    public var last: LocalDay
    public var length: Int
}

/// The best or worst group in a pattern, such as Saturday, with its completion.
public struct PatternExtreme: Sendable, Hashable {
    public var key: Int
    public var completion: Double
}

/// One habit's numbers for a timeframe (design section 4.6, spec 4.13 and HD-04).
public struct HabitStatistics: Sendable, Identifiable {
    public var id: UUID
    public var counts: OutcomeCounts
    public var streaks: StreakSummary
    public var streakUnit: StreakUnit
    /// The average amount on days with something logged, for measured habits.
    public var averageAmount: Double?
    /// The share of complete occurrences finished no later than an hour after their time.
    public var onTimeRate: Double?
    /// The longest run of failed occurrences in the timeframe.
    public var longestGap: Int
    /// Completion by weekday (key: Weekday raw value). Empty for quota habits.
    public var byWeekday: [Int: OutcomeCounts]
    /// Completion by week of the month (1 to 5) and by month of the year (1 to 12).
    public var byWeekOfMonth: [Int: OutcomeCounts]
    public var byMonth: [Int: OutcomeCounts]
    /// Completion of each week in the timeframe, oldest first, keyed by the week's first day.
    public var weekly: [(week: LocalDay, completion: Double)]
    /// Every perfect run ever, oldest first.
    public var runs: [StreakRun]
    /// Completions by when they were logged.
    public var timeOfDay: [TimeOfDay: Int]
    /// Weeks of data still needed before patterns are shown (STA-04). 0 when there is enough.
    public var weeksNeeded: Int

    /// Milestones the habit has passed (HD-04), including in imported history.
    public var milestones: [Int] {
        Milestones.values.filter { $0 <= streaks.bestPerfect }
    }

    public var bestWeekday: PatternExtreme? { Statistics.extreme(byWeekday, best: true) }
    public var worstWeekday: PatternExtreme? { Statistics.extreme(byWeekday, best: false) }
    public var bestWeekOfMonth: PatternExtreme? { Statistics.extreme(byWeekOfMonth, best: true) }
    public var worstWeekOfMonth: PatternExtreme? { Statistics.extreme(byWeekOfMonth, best: false) }
    public var bestMonth: PatternExtreme? { Statistics.extreme(byMonth, best: true) }
    public var worstMonth: PatternExtreme? { Statistics.extreme(byMonth, best: false) }
}

/// The numbers on the Statistics screen.
public struct StatisticsSummary: Sendable {
    public var range: ClosedRange<LocalDay>
    public var counts: OutcomeCounts
    /// Completion now less completion in the period before, from -1 to 1 (STA-03).
    public var change: Double?
    public var perfectDays: Int
    /// The overall streaks, in days (design section 7).
    public var overall: StreakSummary
    public var activeHabits: Int
    public var mostConsistent: UUID?
    public var needsAttention: [UUID]
    public var timeOfDay: [TimeOfDay: Int]
    /// The active habits' own numbers, in sort order.
    public var habits: [HabitStatistics]
    /// Milestones passed by active habits.
    public var milestonesReached: Int
    /// Weeks of data still needed before any pattern shows, from the habit with the most (STA-04).
    public var weeksNeeded: Int
}

public enum Statistics {
    /// Pattern insights need this many weeks of data (STA-04).
    public static let patternWeeks = 4
    /// A weekday, week of the month or month needs this many occurrences to be best or worst.
    public static let patternMinimumOccurrences = 4
    /// "On time" allows an hour after the scheduled time.
    public static let onTimeAllowance: TimeInterval = 60 * 60

    /// Weeks of data still needed for patterns: "2 more weeks of data needed." (STA-04, M3-05).
    public static func weeksNeeded(start: LocalDay, today: LocalDay) -> Int {
        max(0, patternWeeks - max(0, start.days(until: today)) / 7)
    }

    static func extreme(_ groups: [Int: OutcomeCounts], best: Bool) -> PatternExtreme? {
        let candidates = groups
            .filter { $0.value.total >= patternMinimumOccurrences }
            .map { PatternExtreme(key: $0.key, completion: $0.value.completion ?? 0) }
            .sorted { $0.key < $1.key }
        // With one group, or every group equal, nothing is best or worst.
        guard let low = candidates.map(\.completion).min(), let high = candidates.map(\.completion).max(), low < high else { return nil }
        return candidates.first { $0.completion == (best ? high : low) }
    }

    /// A habit's decided occurrences: every closed one, plus the open one once it is complete. An
    /// archived habit counts up to the day before it was archived (STA-05).
    static func decided(_ habit: TrackedHabit, today: LocalDay) -> (all: [OccurrenceResult], closed: [OccurrenceResult], open: OccurrenceResult?) {
        let end = habit.isActive ? today : min(habit.archivedOn ?? today, today)
        var (closed, open) = habit.history.occurrences(through: end)
        if !habit.isActive { open = nil }
        var all = closed
        if let open, open.outcome == .complete { all.append(open) }
        return (all, closed, open)
    }

    static func counts(_ occurrences: [OccurrenceResult], in range: ClosedRange<LocalDay>, today: LocalDay) -> OutcomeCounts {
        var counts = OutcomeCounts()
        for occurrence in occurrences where range.contains(min(occurrence.last, today)) {
            counts.add(occurrence.outcome ?? .failed)
        }
        return counts
    }

    /// One habit's numbers.
    public static func habit(_ habit: TrackedHabit, range: ClosedRange<LocalDay>, today: LocalDay, clock: DayClock) -> HabitStatistics {
        habitStatistics(habit, decided: decided(habit, today: today), range: range, today: today, clock: clock)
    }

    private static func habitStatistics(
        _ habit: TrackedHabit,
        decided: (all: [OccurrenceResult], closed: [OccurrenceResult], open: OccurrenceResult?),
        range: ClosedRange<LocalDay>,
        today: LocalDay,
        clock: DayClock
    ) -> HabitStatistics {
        let history = habit.history
        let week = WeekStart.fixed(history.rules.weekStart)
        var counts = OutcomeCounts()
        var byWeekday: [Int: OutcomeCounts] = [:]
        var byWeekOfMonth: [Int: OutcomeCounts] = [:]
        var byMonth: [Int: OutcomeCounts] = [:]
        var byWeek: [LocalDay: OutcomeCounts] = [:]
        var longestGap = 0
        var gap = 0
        var timed = 0
        var onTime = 0

        for occurrence in decided.all {
            let day = min(occurrence.last, today)
            guard range.contains(day) else { continue }
            let outcome = occurrence.outcome ?? .failed
            counts.add(outcome)
            gap = outcome == .failed ? gap + 1 : 0
            longestGap = max(longestGap, gap)
            byMonth[occurrence.first.month, default: OutcomeCounts()].add(outcome)
            byWeek[week.startOfWeek(containing: occurrence.first), default: OutcomeCounts()].add(outcome)
            guard !history.rules.isQuota(on: occurrence.first) else { continue }
            byWeekday[day.weekday.rawValue, default: OutcomeCounts()].add(outcome)
            byWeekOfMonth[(day.day - 1) / 7 + 1, default: OutcomeCounts()].add(outcome)
            if outcome == .complete, let punctual = wasOnTime(history: history, day: day, clock: clock) {
                timed += 1
                if punctual { onTime += 1 }
            }
        }

        var times: [TimeOfDay: Int] = [:]
        var amountTotal = 0.0
        var amountDays = 0
        for (day, logs) in history.logsByDay where range.contains(day) {
            for log in logs where log.kind != .noteOnly && log.kind != .imported && (log.kind == .slotDone || log.kind == .markComplete || log.amount > 0) {
                // A log filled in on a later day says nothing about when the habit was done.
                guard clock.habitDay(containing: log.loggedAt) == day else { continue }
                times[TimeOfDay(clock.wallClock(at: log.loggedAt).time), default: 0] += 1
            }
            if history.rules.version(on: day).tracking.isMeasured {
                let total = history.progress(on: day).total
                if total > 0 {
                    amountTotal += total
                    amountDays += 1
                }
            }
        }

        return HabitStatistics(
            id: habit.id,
            counts: counts,
            streaks: StreakCalculator.summarize(occurrences: decided.closed, open: decided.open),
            streakUnit: history.streakUnit(today: today),
            averageAmount: amountDays == 0 ? nil : amountTotal / Double(amountDays),
            onTimeRate: timed == 0 ? nil : Double(onTime) / Double(timed),
            longestGap: longestGap,
            byWeekday: byWeekday,
            byWeekOfMonth: byWeekOfMonth,
            byMonth: byMonth,
            weekly: byWeek.sorted { $0.key < $1.key }.map { (week: $0.key, completion: $0.value.completion ?? 0) },
            runs: runs(decided.all),
            timeOfDay: times,
            weeksNeeded: weeksNeeded(start: history.rules.start, today: today)
        )
    }

    /// Consecutive complete occurrences, oldest first.
    static func runs(_ occurrences: [OccurrenceResult]) -> [StreakRun] {
        var runs: [StreakRun] = []
        var continuing = false
        for occurrence in occurrences {
            guard occurrence.outcome == .complete else {
                continuing = false
                continue
            }
            if continuing {
                runs[runs.count - 1].last = occurrence.last
                runs[runs.count - 1].length += 1
            } else {
                runs.append(StreakRun(first: occurrence.first, last: occurrence.last, length: 1))
            }
            continuing = true
        }
        return runs
    }

    /// Whether a complete occurrence's last needed log came no later than an hour after the
    /// scheduled time. With several times, the last one counts. Nil for untimed and imported days,
    /// which have no time to judge.
    static func wasOnTime(history: HabitHistory, day: LocalDay, clock: DayClock) -> Bool? {
        let version = history.rules.version(on: day)
        guard !version.isAnyTime, let logs = history.logsByDay[day], !logs.contains(where: { $0.kind == .imported }) else { return nil }
        let deadlines = version.times.map { clock.instant(ofSlot: $0, onHabitDay: day) }
        guard let deadline = deadlines.max() else { return nil }
        let ordered = logs.filter { $0.kind != .noteOnly }.sorted { $0.loggedAt < $1.loggedAt }
        var soFar: [LogEntry] = []
        for log in ordered {
            soFar.append(log)
            if ProgressCalculator.progress(version: version, logs: soFar).isComplete {
                return log.loggedAt <= deadline.addingTimeInterval(onTimeAllowance)
            }
        }
        return nil
    }

    /// Everything on the Statistics screen for one timeframe (STA-01 to STA-05).
    public static func summary(
        habits: [TrackedHabit],
        timeframe: StatisticsTimeframe,
        today: LocalDay,
        clock: DayClock
    ) -> StatisticsSummary {
        let ordered = habits.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
        let firstDay = Overviews.firstDay(of: ordered)
        let range = timeframe.range(today: today, firstDay: firstDay)
        let previousRange = timeframe.previousRange(today: today, firstDay: firstDay)
        let recent = today.adding(days: -13)...today
        let before = today.adding(days: -27)...today.adding(days: -14)

        var counts = OutcomeCounts()
        var previous = OutcomeCounts()
        var times: [TimeOfDay: Int] = [:]
        var active: [HabitStatistics] = []
        var needsAttention: [UUID] = []

        for habit in ordered {
            let decided = Self.decided(habit, today: today)
            let statistics = habitStatistics(habit, decided: decided, range: range, today: today, clock: clock)
            counts = counts + statistics.counts
            if let previousRange {
                previous = previous + Self.counts(decided.all, in: previousRange, today: today)
            }
            times.merge(statistics.timeOfDay, uniquingKeysWith: +)
            guard habit.isActive, !habit.history.rules.startsLater(than: today) else { continue }
            active.append(statistics)
            // Needs attention: at least 20 points lower over the last 14 days than the 14 before.
            if let now = Self.counts(decided.all, in: recent, today: today).completion,
               let then = Self.counts(decided.all, in: before, today: today).completion,
               then - now >= 0.2 - 1e-9 {
                needsAttention.append(habit.id)
            }
        }

        let consistent = active
            .filter { $0.weeksNeeded == 0 && $0.counts.completion != nil }
            .max { a, b in
                let left = a.counts.completion ?? 0, right = b.counts.completion ?? 0
                return left == right ? a.streaks.currentPerfect < b.streaks.currentPerfect : left < right
            }

        var days: [DayOverview] = []
        if let firstDay, firstDay <= today {
            days = (firstDay...today).map { Overviews.overview(of: $0, today: today, habits: ordered) }
        }

        var change: Double?
        if let now = counts.completion, let then = previous.completion {
            change = now - then
        }
        return StatisticsSummary(
            range: range,
            counts: counts,
            change: change,
            perfectDays: days.filter { range.contains($0.day) && $0.isPerfect }.count,
            overall: DayScore.overallStreaks(days: days.map(\.outcomes), lastIsOpen: true),
            activeHabits: active.count,
            mostConsistent: consistent?.id,
            needsAttention: needsAttention,
            timeOfDay: times,
            habits: active,
            milestonesReached: active.reduce(0) { $0 + $1.milestones.count },
            weeksNeeded: active.map(\.weeksNeeded).min() ?? patternWeeks
        )
    }
}

/// The order of a group of cards and which are hidden (SED-01 to SED-03). Cards are named by text,
/// so a layout saved by one version still works after cards are added or removed.
public struct CardLayout: Sendable, Hashable, Codable {
    /// Cards in the user's order. Cards not listed come after these, in their default order.
    public private(set) var order: [String]
    public private(set) var hidden: Set<String>

    public init(order: [String] = [], hidden: Set<String> = []) {
        self.order = order
        self.hidden = hidden
    }

    /// Every available card in order, with hidden ones at the bottom (SED-02).
    public func arranged(_ available: [String]) -> [String] {
        let known = order.filter(available.contains)
        let all = known + available.filter { !known.contains($0) }
        return all.filter { !hidden.contains($0) } + all.filter(hidden.contains)
    }

    public func visible(_ available: [String]) -> [String] {
        arranged(available).filter { !hidden.contains($0) }
    }

    public func isHidden(_ card: String) -> Bool { hidden.contains(card) }

    public mutating func setHidden(_ card: String, _ hide: Bool, available: [String]) {
        if hide { hidden.insert(card) } else { hidden.remove(card) }
        order = arranged(available)
    }

    /// Saves a new order after a drag.
    public mutating func reorder(_ cards: [String]) {
        order = cards
        order = arranged(cards)
    }
}
