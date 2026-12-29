import Foundation

/// What a completion log records (spec 9.1).
public enum LogKind: String, Sendable, Hashable, Codable {
    /// A simple habit's slot marked done.
    case slotDone
    /// An amount added to a measured habit. Can be negative, to correct the total (LOG-04).
    case amount
    /// "Single tap completes": the whole occurrence marked complete. On a measured habit it
    /// carries the amount that was still needed (OUT-03).
    case markComplete
    /// A note with no change to progress (LOG-06).
    case noteOnly
    /// One day imported from Habitify, with its amount and Habitify's status (IMP-20). Read-only.
    case imported
}

/// Habitify's own word for an imported day. Only `skipped` changes how the day is judged: it
/// becomes not due. The others are kept for reference, because the amount against the target
/// decides the day (IMP-20, R14).
public enum ImportedStatus: String, Sendable, Hashable, Codable {
    case completed, failed, skipped
}

/// One entry in a habit's log. Logs are only ever added, never edited in place (SYN-01).
public struct LogEntry: Sendable, Hashable, Identifiable {
    public var id: UUID
    /// The day of the occurrence this log belongs to (after the day boundary, DAY-01).
    public var day: LocalDay
    public var kind: LogKind
    /// The slot for slotDone logs, or nil for an untimed slot.
    public var slot: WallClockTime?
    /// The amount for amount and markComplete logs on measured habits.
    public var amount: Double
    public var note: String
    /// When the log was written.
    public var loggedAt: Date
    /// The user action that created this log. Undo removes every log of one action (DV-08).
    public var actionID: UUID
    /// Habitify's status, for imported logs only.
    public var importedStatus: ImportedStatus?

    public init(
        id: UUID = UUID(),
        day: LocalDay,
        kind: LogKind,
        slot: WallClockTime? = nil,
        amount: Double = 0,
        note: String = "",
        loggedAt: Date = Date(),
        actionID: UUID = UUID(),
        importedStatus: ImportedStatus? = nil
    ) {
        self.id = id
        self.day = day
        self.kind = kind
        self.slot = slot
        self.amount = amount
        self.note = note
        self.loggedAt = loggedAt
        self.actionID = actionID
        self.importedStatus = importedStatus
    }
}

/// Where an occurrence stands so far (spec 3.3). An open occurrence shows "to do" or "in progress"
/// until it is complete or partial; once its window closes, `outcome` says how it ended.
public enum ProgressState: Sendable, Hashable {
    /// Nothing logged.
    case toDo
    /// Something logged, but not yet partial.
    case inProgress
    case partial
    case complete
}

/// The progress of one occurrence, worked out from its logs (OUT-01).
public struct OccurrenceProgress: Sendable, Hashable {
    public var state: ProgressState
    /// The slots that are done, for simple habits. Contains nil for a done untimed slot.
    public var doneSlots: Set<WallClockTime?>
    /// The total so far, for measured habits.
    public var total: Double
    /// The number of slots in the occurrence (1 for "Any time").
    public var slotCount: Int

    /// How the occurrence ended, once its window has closed (G4). An occurrence that isn't at least
    /// partial has failed.
    public var outcome: Outcome {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return .failed
        }
    }

    /// The outcome so far of an open occurrence, for streaks (STK-02): nil until it is at least
    /// partial, so it never breaks a streak.
    public var openOutcome: Outcome? {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return nil
        }
    }

    public var isComplete: Bool { state == .complete }

    /// How full the row's circle is, from 0 to 1.
    public func fraction(measure: Measure?) -> Double {
        if let measure {
            guard measure.target > 0 else { return state == .complete ? 1 : 0 }
            return min(max(total / measure.target, 0), 1)
        }
        guard slotCount > 0 else { return 0 }
        return Double(doneSlots.count) / Double(slotCount)
    }

    /// How much of the occurrence is done, from 0 to 1, for the percentage triggers (TRG-04): 10 of 20 pages
    /// is 0.5, and so is 1 of 2 times. Unlike the circle, it is 1 whenever the occurrence is complete.
    public func share(measure: Measure?) -> Double {
        isComplete ? 1 : fraction(measure: measure)
    }

    /// Whether one slot is done.
    public func isDone(slot: WallClockTime?) -> Bool {
        doneSlots.contains(slot)
    }

    /// The first slot not yet done, in time order, or nil if all are done.
    public func nextUndoneSlot(in slots: [WallClockTime?]) -> WallClockTime?? {
        slots.first { !doneSlots.contains($0) }
    }
}

public enum ProgressCalculator {
    /// Works out the progress of the occurrence on one day from that day's logs.
    ///
    /// - Simple habits: complete when every slot is done, partial when some are (OUT table).
    ///   Several "slot done" or "mark complete" logs for the same slot count once, so two devices
    ///   marking the same habit done offline count once (SYN-02).
    /// - Measured habits: the total of the day's amounts against the version's target. With
    ///   several times, the target applies to the whole occurrence (OUT-02).
    public static func progress(version: HabitVersion, logs: [LogEntry]) -> OccurrenceProgress {
        let slots = version.slots
        switch version.tracking {
        case .simple:
            var done = Set<WallClockTime?>()
            for log in logs {
                switch log.kind {
                case .markComplete:
                    done.formUnion(slots)
                case .slotDone:
                    // A slot that no longer exists (after an edit to the times) still counts
                    // towards the occurrence: it fills the first undone slot.
                    if slots.contains(log.slot) {
                        done.insert(log.slot)
                    } else if let free = slots.first(where: { !done.contains($0) }) {
                        done.insert(free)
                    }
                case .amount:
                    // A habit changed from measured to simple keeps its logs (EDT-03); an amount
                    // logged on a simple day counts as done.
                    if log.amount > 0, let free = slots.first(where: { !done.contains($0) }) {
                        done.insert(free)
                    }
                case .imported:
                    // IMP-20: a simple habit is complete when anything was logged.
                    if log.amount > 0 { done.formUnion(slots) }
                case .noteOnly:
                    break
                }
            }
            let state: ProgressState
            if done.count >= slots.count {
                state = .complete
            } else if done.isEmpty {
                state = .toDo
            } else {
                state = .partial
            }
            return OccurrenceProgress(state: state, doneSlots: done, total: Double(done.count), slotCount: slots.count)

        case .measured(let measure):
            var total = 0.0
            var marked = false
            for log in logs {
                switch log.kind {
                case .amount, .markComplete, .imported:
                    total += log.amount
                    if log.kind == .markComplete && log.amount == 0 { marked = true }
                case .slotDone:
                    // A habit changed from simple to measured: an old "done" counts as complete.
                    marked = true
                case .noteOnly:
                    break
                }
            }
            total = Amount.rounded(total)
            let state: ProgressState
            if marked || Amount.isAtLeast(total, measure.target) {
                state = .complete
            } else if total > 0 && Amount.isAtLeast(total, measure.partialThreshold) {
                state = .partial
            } else if total > 0 {
                state = .inProgress
            } else {
                state = .toDo
            }
            return OccurrenceProgress(state: state, doneSlots: [], total: total, slotCount: slots.count)
        }
    }

    /// The amount still needed to reach the target, logged by "single tap completes" on a measured
    /// habit so that Statistics totals stay honest (OUT-03).
    public static func amountStillNeeded(measure: Measure, progress: OccurrenceProgress) -> Double {
        max(Amount.rounded(measure.target - progress.total), 0)
    }
}

/// Progress towards a quota in one period, such as "1 of 3 this week" (DV-02).
public struct QuotaProgress: Sendable, Hashable {
    public var period: ClosedRange<LocalDay>
    public var per: QuotaPeriod
    /// The days in the period on which the habit was done.
    public var doneDays: Set<LocalDay>
    /// How many different days are needed.
    public var times: Int
    /// How many done days make the period partial.
    public var partialDays: Int

    public var doneCount: Int { doneDays.count }
    public var isMet: Bool { doneCount >= times }

    public var state: ProgressState {
        if isMet { return .complete }
        if doneCount >= partialDays { return .partial }
        return doneCount > 0 ? .inProgress : .toDo
    }
}

/// One occurrence for streaks: a due day, or a whole quota period.
public struct OccurrenceResult: Sendable, Hashable {
    /// The first day of the occurrence.
    public var first: LocalDay
    /// The last day of the occurrence: its window closes at the end of this day.
    public var last: LocalDay
    /// How it ended, or for the open occurrence, how it stands so far (nil until it is at least
    /// partial).
    public var outcome: Outcome?
}

/// A habit's rules and logs together, for working out progress and streaks.
public struct HabitHistory: Sendable {
    public var rules: HabitRules
    /// Logs grouped by the day of their occurrence.
    public var logsByDay: [LocalDay: [LogEntry]]

    public init(rules: HabitRules, logs: [LogEntry]) {
        self.rules = rules
        self.logsByDay = Dictionary(grouping: logs, by: \.day)
        // Days skipped in Habitify are not due, so a skip neither grows nor breaks a streak (FD13).
        self.rules.skippedDays = Set(logs.lazy.filter { $0.importedStatus == .skipped }.map(\.day))
        // "After last completion" schedules count from the last completion (design 4.5), so the
        // rules need to know the completed days.
        if rules.versions.contains(where: { $0.frequency.isAfterCompletion }) {
            var completed = Set<LocalDay>()
            for day in logsByDay.keys where ProgressCalculator.progress(version: rules.version(on: day), logs: logsByDay[day] ?? []).isComplete {
                completed.insert(day)
            }
            self.rules.completedDays = completed
        }
    }

    /// The progress of one day, judged with the version in force that day. Days that aren't due
    /// can still have extra logs (DV-13), and are judged the same way. For a quota habit this is
    /// the day's own log; use `quotaProgress(containing:)` for the period.
    public func progress(on day: LocalDay) -> OccurrenceProgress {
        ProgressCalculator.progress(version: rules.version(on: day), logs: logsByDay[day] ?? [])
    }

    /// Progress towards the quota in the period containing `day`, for quota habits (DV-02, M2-03).
    /// Only days within the habit's active days count.
    public func quotaProgress(containing day: LocalDay) -> QuotaProgress? {
        let version = rules.version(on: day)
        guard let quota = version.frequency.quota else { return nil }
        let period = QuotaPeriods.period(containing: day, per: quota.per, weekStart: rules.weekStart)
        var done = Set<LocalDay>()
        for (logDay, _) in logsByDay where period.contains(logDay) && logDay >= rules.start {
            if rules.version(on: logDay).frequency.isQuota && progress(on: logDay).isComplete {
                done.insert(logDay)
            }
        }
        return QuotaProgress(
            period: period,
            per: quota.per,
            doneDays: done,
            times: quota.times,
            partialDays: QuotaPeriods.partialDays(times: quota.times, partialMinimum: version.partialMinimum)
        )
    }

    /// The state shown on a row and used for feedback: the period's progress for quota habits,
    /// otherwise the day's own progress.
    public func displayState(on day: LocalDay) -> ProgressState {
        quotaProgress(containing: day)?.state ?? progress(on: day).state
    }

    /// Every occurrence from the start to the one that contains `today`, oldest first (spec 3.2).
    ///
    /// - Daily-based schedules: one occurrence per due day.
    /// - Quotas: one occurrence per due week or month (STK-05).
    /// - Every occurrence that closed before today has an outcome; the open one (today's day, or
    ///   the current period) has one only once it is at least partial, so it never breaks a
    ///   streak (STK-02). Not-due days are skipped (STK-03).
    public func occurrences(through today: LocalDay) -> (closed: [OccurrenceResult], open: OccurrenceResult?) {
        var closed: [OccurrenceResult] = []
        var open: OccurrenceResult?
        var day = rules.start
        let lastDay = rules.lastDay
        let finalDay = lastDay.map { min($0, today) } ?? today
        while day <= finalDay {
            let version = rules.version(on: day)
            if let quota = version.frequency.quota {
                let period = QuotaPeriods.period(containing: day, per: quota.per, weekStart: rules.weekStart)
                // The part of the period this version covers.
                let nextVersion = rules.versions.first { $0.effectiveFrom > day }?.effectiveFrom
                var segmentEnd = period.upperBound
                if let nextVersion, nextVersion <= segmentEnd { segmentEnd = nextVersion.adding(days: -1) }
                if rules.isDue(on: day) || (day...segmentEnd).contains(where: rules.isDue(on:)) {
                    let progress = quotaProgress(containing: day)!
                    if period.upperBound < today {
                        closed.append(OccurrenceResult(first: period.lowerBound, last: period.upperBound, outcome: Self.outcome(progress.state)))
                    } else {
                        open = OccurrenceResult(first: period.lowerBound, last: period.upperBound, outcome: Self.openOutcome(progress.state))
                    }
                }
                day = segmentEnd.adding(days: 1)
                continue
            }
            if rules.isDue(on: day) {
                let progress = self.progress(on: day)
                if day < today {
                    closed.append(OccurrenceResult(first: day, last: day, outcome: progress.outcome))
                } else {
                    open = OccurrenceResult(first: day, last: day, outcome: progress.openOutcome)
                }
            }
            day = day.adding(days: 1)
        }
        return (closed, open)
    }

    private static func outcome(_ state: ProgressState) -> Outcome {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return .failed
        }
    }

    private static func openOutcome(_ state: ProgressState) -> Outcome? {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return nil
        }
    }

    /// Current and best streaks (spec 3.4). Every occurrence that closed before today counts; the
    /// open one never breaks a streak. Not-due days are skipped, and extra logs on them never help
    /// or hurt (STK-03, DV-13).
    public func streaks(today: LocalDay) -> StreakSummary {
        let (closed, open) = occurrences(through: today)
        return StreakCalculator.summarize(occurrences: closed, open: open)
    }

    /// The unit a streak is counted in (STK-05): days for habits due every day, weeks or months for
    /// quotas, and occurrences for everything else.
    public func streakUnit(today: LocalDay) -> StreakUnit {
        let version = rules.version(on: today)
        if version.cycle == nil {
            switch version.frequency {
            case .everyDay: return .days
            case .quota(_, .week): return .weeks
            case .quota(_, .month): return .months
            default: break
            }
        }
        return .occurrences
    }
}

/// What a streak is counted in (STK-05).
public enum StreakUnit: Sendable, Hashable {
    case days
    case weeks
    case months
    case occurrences
}
