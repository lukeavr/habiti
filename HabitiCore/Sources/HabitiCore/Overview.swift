import Foundation

/// A habit with its history, for the Week, Month and Year views and Statistics.
public struct TrackedHabit: Sendable, Identifiable {
    public var id: UUID
    public var sortOrder: Int
    public var history: HabitHistory
    /// False once the habit is archived or has ended.
    public var isActive: Bool
    /// The day the habit was archived. It counts for the days before it (STA-05).
    public var archivedOn: LocalDay?

    public init(id: UUID, sortOrder: Int, history: HabitHistory, isActive: Bool = true, archivedOn: LocalDay? = nil) {
        self.id = id
        self.sortOrder = sortOrder
        self.history = history
        self.isActive = isActive
        self.archivedOn = archivedOn
    }

    /// Whether the habit counts towards `day`'s score: it has an occurrence due that day, isn't a
    /// quota habit (PRF-01, PRF-05), and wasn't archived yet.
    public func counts(on day: LocalDay, today: LocalDay) -> Bool {
        guard isActive || day < min(archivedOn ?? today, today) else { return false }
        guard !history.rules.isQuota(on: day) else { return false }
        return history.rules.isDue(on: day)
    }
}

/// How one day went, for the Week bars and heat maps (PRF-03). Week, Month and Year views all use
/// this, so the same day has the same shading everywhere (M3-01).
public struct DayOverview: Sendable, Hashable {
    public var day: LocalDay
    /// The outcome of each habit due that day. Nil for one that is still open (PRF-04).
    public var outcomes: [Outcome?]

    public init(day: LocalDay, outcomes: [Outcome?]) {
        self.day = day
        self.outcomes = outcomes
    }

    public var dueCount: Int { outcomes.count }
    public var doneCount: Int { outcomes.filter { $0 == .complete }.count }
    /// From 0 to 1, or nil when nothing was due.
    public var score: Double? { DayScore.score(outcomes) }
    public var shading: DayScore.Shading { DayScore.shading(score) }
    public var isPerfect: Bool { DayScore.isPerfect(outcomes) }
}

public enum Overviews {
    /// Works out one day. A future day has nothing due yet.
    public static func overview(of day: LocalDay, today: LocalDay, habits: [TrackedHabit]) -> DayOverview {
        guard day <= today else { return DayOverview(day: day, outcomes: []) }
        let outcomes: [Outcome?] = habits.filter { $0.counts(on: day, today: today) }.map { habit in
            let progress = habit.history.progress(on: day)
            return day < today ? progress.outcome : progress.openOutcome
        }
        return DayOverview(day: day, outcomes: outcomes)
    }

    /// The first day any habit could be due, or nil with no habits.
    public static func firstDay(of habits: [TrackedHabit]) -> LocalDay? {
        habits.map(\.history.rules.start).min()
    }
}

/// How one day of a single habit is drawn in Habit detail's heat map (HD-03).
public enum HabitDayCell: Sendable, Hashable {
    case notDue
    case failed
    case partial
    case complete
    /// Due today and still open, or in the future.
    case open
}

extension TrackedHabit {
    /// The heat-map cell for `day` (HD-03). A quota habit has no single due day, so the days it was
    /// done are complete and the others are not due.
    public func cell(on day: LocalDay, today: LocalDay) -> HabitDayCell {
        guard day <= today, day >= history.rules.start else { return .notDue }
        let progress = history.progress(on: day)
        if history.rules.isQuota(on: day) {
            return progress.isComplete ? .complete : .notDue
        }
        guard counts(on: day, today: today) else { return .notDue }
        switch progress.state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return day == today ? .open : .failed
        }
    }
}
