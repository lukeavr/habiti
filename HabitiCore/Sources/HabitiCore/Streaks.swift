import Foundation

/// How a closed occurrence ended (spec section 3.3). Outcomes are always worked out from the
/// log, never stored (OUT-01).
public enum Outcome: Sendable, Hashable, Codable {
    case complete
    case partial
    case failed
}

/// Current and best streaks for one habit (spec section 3.4).
public struct StreakSummary: Sendable, Hashable {
    /// Consecutive complete occurrences, ending now (STK-01, STK-02).
    public var currentPerfect: Int
    /// Consecutive complete or partial occurrences, ending now.
    public var currentPartial: Int
    /// The longest perfect run ever recorded (STK-04).
    public var bestPerfect: Int
    /// The longest partial run ever recorded.
    public var bestPartial: Int
    /// The first day of the current perfect run, or nil when it is 0. A milestone is celebrated
    /// once per run (MIL-04, MIL-06), so this tells one run from the next.
    public var currentPerfectStart: LocalDay?

    public init(currentPerfect: Int = 0, currentPartial: Int = 0, bestPerfect: Int = 0, bestPartial: Int = 0) {
        self.currentPerfect = currentPerfect
        self.currentPartial = currentPartial
        self.bestPerfect = bestPerfect
        self.bestPartial = bestPartial
    }
}

public enum StreakCalculator {
    /// Works out streaks from a habit's occurrences.
    ///
    /// - Parameters:
    ///   - closed: The outcomes of closed occurrences, oldest first. Not-due days are simply absent,
    ///     so they neither add to nor break a streak (STK-03).
    ///   - open: The outcome so far of the occurrence that is still open (today), or nil if it has
    ///     nothing logged yet or there is none. An open occurrence never breaks a streak; it only
    ///     adds to one once it is complete (perfect) or at least partial (partial) (STK-02).
    public static func summarize(closed: [Outcome], open: Outcome? = nil) -> StreakSummary {
        var summary = StreakSummary()
        var perfectRun = 0
        var partialRun = 0

        func record(_ outcome: Outcome) {
            perfectRun = outcome == .complete ? perfectRun + 1 : 0
            partialRun = outcome == .failed ? 0 : partialRun + 1
            summary.bestPerfect = max(summary.bestPerfect, perfectRun)
            summary.bestPartial = max(summary.bestPartial, partialRun)
        }

        closed.forEach(record)
        summary.currentPerfect = perfectRun
        summary.currentPartial = partialRun

        if let open {
            if open == .complete {
                summary.currentPerfect += 1
            }
            if open != .failed {
                summary.currentPartial += 1
            }
            summary.bestPerfect = max(summary.bestPerfect, summary.currentPerfect)
            summary.bestPartial = max(summary.bestPartial, summary.currentPartial)
        }
        return summary
    }

    /// Works out streaks from occurrences with their days, so the current perfect run's first day
    /// is known (MIL-06).
    public static func summarize(occurrences closed: [OccurrenceResult], open: OccurrenceResult?) -> StreakSummary {
        var summary = summarize(closed: closed.map { $0.outcome ?? .failed }, open: open?.outcome)
        var all = closed
        if let open, open.outcome == .complete { all.append(open) }
        if summary.currentPerfect > 0 {
            let run = all.suffix(summary.currentPerfect)
            summary.currentPerfectStart = run.first?.first
        }
        return summary
    }

    /// Streaks for a simple, one-slot habit on a daily-based schedule.
    ///
    /// Each due day before `today` is closed: complete if it is in `doneDays`, failed otherwise.
    /// Today, if due, is open: it counts once done and never breaks a streak.
    public static func summarize(schedule: Schedule, doneDays: Set<LocalDay>, today: LocalDay) -> StreakSummary {
        let yesterday = today.adding(days: -1)
        let closed = schedule.occurrences(from: schedule.start, through: yesterday)
            .map { doneDays.contains($0) ? Outcome.complete : .failed }
        let open: Outcome? = schedule.isDue(on: today) && doneDays.contains(today) ? .complete : nil
        return summarize(closed: closed, open: open)
    }
}

/// Streak milestones (STK-07): they apply to the perfect streak only, in the habit's own unit.
public enum Milestones {
    /// 7, 30, every 100 up to 10,000 (more than 27 years of days), and the first five years, in order.
    public static let values = ([7, 30, 365, 730, 1_095, 1_460, 1_825] + Array(stride(from: 100, through: 10_000, by: 100))).sorted()

    /// The milestone a change in the perfect streak reaches, if any: the highest milestone above
    /// `before` and at most `after`.
    public static func reached(before: Int, after: Int) -> Int? {
        values.last { $0 > before && $0 <= after }
    }

    /// The highest milestone a streak has passed, if any.
    public static func highest(atMost streak: Int) -> Int? {
        values.last { $0 <= streak }
    }

    /// Milestone values in years, for wording such as "1 year of Meditate." (design 2.6).
    public static func years(_ value: Int) -> Int? {
        value >= 365 && value % 365 == 0 ? value / 365 : nil
    }
}

/// Day scores, shading and the overall streaks (spec 3.5).
public enum DayScore {
    /// The four shading steps of the accent colour (spec 2.4, PRF-03).
    public enum Shading: Int, Sendable, Hashable, Comparable {
        case none, some, most, all

        public static func < (lhs: Shading, rhs: Shading) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The day score: the average over due habits, where complete counts 1, partial 0.5 and failed
    /// 0 (PRF-03). Open occurrences (nil) count as 0 until they are done (PRF-04). Nil when nothing
    /// was due.
    public static func score(_ outcomes: [Outcome?]) -> Double? {
        guard !outcomes.isEmpty else { return nil }
        let total = outcomes.reduce(0.0) { sum, outcome in
            switch outcome {
            case .complete: return sum + 1
            case .partial: return sum + 0.5
            case .failed, nil: return sum
            }
        }
        return total / Double(outcomes.count)
    }

    /// 0 is none; above 0 to below 0.5 is some; 0.5 to below 1 is most; 1 is all (PRF-03).
    public static func shading(_ score: Double?) -> Shading {
        guard let score, score > 0 else { return .none }
        if score >= 1 - 1e-9 { return .all }
        return score >= 0.5 ? .most : .some
    }

    /// A perfect day: every due habit complete (PRF-02). A day with nothing due isn't one.
    public static func isPerfect(_ outcomes: [Outcome?]) -> Bool {
        !outcomes.isEmpty && outcomes.allSatisfy { $0 == .complete }
    }

    /// The overall streaks (design section 7): perfect counts consecutive perfect days, partial
    /// counts consecutive days on which every due habit was at least partial. Days with nothing
    /// due are skipped (PRF-02). The last day, if `lastIsOpen`, only adds to a streak and never
    /// breaks one (STK-02).
    public static func overallStreaks(days: [[Outcome?]], lastIsOpen: Bool) -> StreakSummary {
        var closed: [Outcome] = []
        var open: Outcome?
        for (index, outcomes) in days.enumerated() where !outcomes.isEmpty {
            let isOpen = lastIsOpen && index == days.count - 1
            let outcome: Outcome?
            if outcomes.allSatisfy({ $0 == .complete }) {
                outcome = .complete
            } else if outcomes.allSatisfy({ $0 == .complete || $0 == .partial }) {
                outcome = .partial
            } else {
                outcome = isOpen ? nil : .failed
            }
            if isOpen { open = outcome } else { closed.append(outcome ?? .failed) }
        }
        return StreakCalculator.summarize(closed: closed, open: open)
    }
}
