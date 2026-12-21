import Foundation

/// A feedback moment with its own haptic, sound and animation (design section 2.3).
public enum FeedbackMoment: String, Sendable, Hashable, CaseIterable, Codable {
    case milestone
    case perfectDay
    case early
    case normal
    case partial
}

/// What to play after a log (spec 3.6).
public enum FeedbackDecision: Sendable, Hashable {
    /// One of the five moments, with its haptic, sound and animation.
    case moment(FeedbackMoment)
    /// Only the light selection tick (FBK-01).
    case tick
}

/// Which feedback plays after a log (spec 3.6). Only the highest-priority feedback plays when
/// several apply at once: milestone, then perfect day, early completion, normal completion and
/// partial log.
public enum FeedbackRules {
    /// Decides the feedback for one log made in the app.
    ///
    /// - Parameters:
    ///   - isPastDay: The log is for a day before today.
    ///   - before: The occurrence's state before the log (the period's, for quota habits).
    ///   - after: The state after the log.
    ///   - milestone: The milestone this log makes the perfect streak reach, if any (STK-07).
    ///   - perfectDayBefore: Today was already a perfect day before the log.
    ///   - perfectDayAfter: Today is a perfect day after the log (PRF-02).
    ///   - early: The completion came before the earliest slot not yet done.
    public static func decide(
        isPastDay: Bool,
        before: ProgressState,
        after: ProgressState,
        milestone: Int?,
        perfectDayBefore: Bool,
        perfectDayAfter: Bool,
        early: Bool
    ) -> FeedbackDecision {
        // A milestone always celebrates, even for a past day (FBK-01).
        if milestone != nil {
            return .moment(.milestone)
        }
        // Logs for past days play only the tick (FBK-01).
        if isPastDay {
            return .tick
        }
        if after == .complete && before != .complete {
            if perfectDayAfter && !perfectDayBefore { return .moment(.perfectDay) }
            if early { return .moment(.early) }
            return .moment(.normal)
        }
        if after == .partial && before != .partial && before != .complete {
            return .moment(.partial)
        }
        // A log that doesn't change the outcome, such as adding to a complete habit.
        return .tick
    }

    /// Whether a completion made at `now` is early: before the time of the earliest slot not yet
    /// done (spec 3.6). Untimed habits are never early.
    ///
    /// - Parameters:
    ///   - slots: The occurrence's slots in day order (nil for "Any time").
    ///   - doneBefore: The slots done before this log.
    ///   - now: The current time.
    ///   - dayStart: The day boundary, so times after midnight count as late in the day.
    public static func isEarly(slots: [WallClockTime?], doneBefore: Set<WallClockTime?>, now: WallClockTime, dayStart: WallClockTime = .midnight) -> Bool {
        let undone = slots.filter { !doneBefore.contains($0) }
        guard let first = undone.first, let time = first else { return false }
        let earliest = undone.compactMap { $0 }.min {
            DayPlanner.minutesIntoDay($0, dayStart: dayStart) < DayPlanner.minutesIntoDay($1, dayStart: dayStart)
        } ?? time
        return DayPlanner.minutesIntoDay(now, dayStart: dayStart) < DayPlanner.minutesIntoDay(earliest, dayStart: dayStart)
    }
}
