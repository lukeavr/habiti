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
