import Foundation
import HabitiCore
import Observation
import SwiftData

/// A short message with an Undo button, shown for 4 seconds after a completion or an archive
/// (DV-08, spec 4.9).
struct UndoToast: Identifiable, Equatable {
    enum Action: Equatable {
        /// Remove the logs one action created (SYN-01).
        case removeLogs(UUID)
        /// Bring an archived habit back.
        case unarchive(UUID)
        /// Nothing to undo: an information message only.
        case none
    }

    let id = UUID()
    let message: String
    let action: Action
}

/// A feedback moment that a row plays its animation for (design Figure 3).
struct FeedbackEvent: Equatable {
    let id = UUID()
    let habitID: UUID
    let day: LocalDay
    /// The row's slot, so only the row that was tapped animates when a habit appears several
    /// times. Nil means every row of the habit.
    let slot: WallClockTime??
    let moment: FeedbackMoment
}

/// The full-screen milestone celebration (spec 4.16).
struct Celebration: Identifiable, Equatable {
    let id = UUID()
    let habitName: String
    let value: Int
    let unit: StreakUnit
    /// True when this run is also the habit's best ever.
    let isBest: Bool
    /// Reached from a notification while the app was closed (MIL-05).
    let whileAway: Bool
    /// Every habit due today is done (PRF-06). `value` is then how many habits that is.
    var isPerfectDay = false

    static func perfectDay(habits: Int) -> Celebration {
        Celebration(habitName: "", value: habits, unit: .days, isBest: false, whileAway: false, isPerfectDay: true)
    }
}

/// Where a log came from (spec 9.1).
enum LogSource: String {
    case app, notification, widget, shortcut, `import`
}

/// Every change to habits and logs goes through here, so the app, notifications, and later
/// widgets and Shortcuts, run the same code (WID-02).
@MainActor
@Observable
final class HabitStore {
    let context: ModelContext
    let settings: AppSettings

    /// The toast currently shown, if any.
    var toast: UndoToast?
    /// The last feedback moment, for the row animations.
    private(set) var lastFeedback: FeedbackEvent?
    /// Milestone celebrations waiting to be shown, oldest first (spec 4.16).
    var celebrations: [Celebration] = []
    /// Goes up by one after each completion. Kept for UI tests and simple observers.
    private(set) var completionCount = 0

    /// Called after any change to habits or logs, so reminders are rescheduled (NTF-02, EVE-02).
    @ObservationIgnored var onChange: () -> Void = {}
    /// Sends the signals of Shortcuts triggers (TRG-05).
    @ObservationIgnored var onSignals: ([ShortcutTrigger]) -> Void = { _ in }
    /// Plays haptics and sounds. Replaced in tests.
    @ObservationIgnored var feedback: any FeedbackPlaying = FeedbackPlayer.shared

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
    }

    var today: LocalDay { settings.today }

    // MARK: Cached histories

    /// Goes up by one after every change. Views that read a cached value also read this, so they
    /// redraw when something changes.
    private(set) var revision = 0
    /// Turning stored logs into a history takes time with years of data, so each habit's history is
    /// kept until the habit changes.
    @ObservationIgnored private var cachedHistories: [UUID: HabitHistory] = [:]
    @ObservationIgnored private var cachedOverviews: [LocalDay: DayOverview] = [:]
    @ObservationIgnored private var cachedTracked: [TrackedHabit]?
    @ObservationIgnored private var overviewsToday: LocalDay?

    /// Forgets cached values: one habit's, or every habit's when `habit` is nil.
    func invalidate(_ habit: Habit? = nil) {
        if let habit { cachedHistories[habit.id] = nil } else { cachedHistories = [:] }
        cachedOverviews = [:]
        cachedTracked = nil
        revision += 1
    }

    func history(of habit: Habit) -> HabitHistory {
        _ = revision
        if let cached = cachedHistories[habit.id] { return cached }
        let history = habit.history
        cachedHistories[habit.id] = history
        return history
    }

    func histories(of habits: [Habit]) -> [UUID: HabitHistory] {
        Dictionary(habits.map { ($0.id, history(of: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Every habit, archived ones included, for the overviews and Statistics.
    func trackedHabits() -> [TrackedHabit] {
        _ = revision
        if let cachedTracked { return cachedTracked }
        let tracked = allHabits().map {
            TrackedHabit(id: $0.id, sortOrder: $0.sortOrder, history: history(of: $0), isActive: $0.isActive, archivedOn: $0.archivedOn)
        }
        cachedTracked = tracked
        return tracked
    }

    /// One day's score for the Week, Month and Year views (PRF-03, M3-01).
    func overview(of day: LocalDay, today: LocalDay) -> DayOverview {
        _ = revision
        if overviewsToday != today {
            overviewsToday = today
            cachedOverviews = [:]
        }
        if let cached = cachedOverviews[day] { return cached }
        let overview = Overviews.overview(of: day, today: today, habits: trackedHabits())
        cachedOverviews[day] = overview
        return overview
    }

    // MARK: Habits

    func allHabits() -> [Habit] {
        let descriptor = FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func habit(id: UUID) -> Habit? {
        allHabits().first { $0.id == id }
    }

    /// Creates a habit from the add sheet. New habits go to the end of the sort order (ADD-03).
    @discardableResult
    func create(from draft: HabitDraft) -> Habit {
        let nextOrder = (allHabits().map(\.sortOrder).max() ?? -1) + 1
        let habit = Habit(name: draft.trimmedName, icon: draft.icon, sortOrder: nextOrder, startDay: draft.start.number)
        context.insert(habit)
        apply(draft, to: habit)
        let version = ScheduleVersion()
        version.update(from: draft.version(effectiveFrom: draft.start), dayBoundary: settings.dayBoundary)
        context.insert(version)
        version.habit = habit
        save()
        return habit
    }

    /// Saves the edit sheet. Name and icon apply everywhere; schedule, times and tracking changes
    /// apply from today (EDT-01).
    func update(_ habit: Habit, from draft: HabitDraft) {
        apply(draft, to: habit)
        var rules = habit.rules
        rules.apply(draft.version(effectiveFrom: today), today: today)
        replaceVersions(of: habit, with: rules.versions)
        save()
    }

    private func apply(_ draft: HabitDraft, to habit: Habit) {
        habit.name = draft.trimmedName
        habit.icon = draft.icon
        habit.startDay = draft.start.number
        habit.setEnd(draft.end)
        habit.reminderOn = draft.hasTimes ? draft.reminderOn : false
        habit.tapOverride = draft.tapOverride?.rawValue
        habit.tapAmount = draft.tapOverride == .addAmount ? draft.trackingValue.measure?.tapAmount(draft.tapAmount) : nil
        habit.swipeOverride = draft.swipeOverride?.rawValue
    }

    private func replaceVersions(of habit: Habit, with versions: [HabitVersion]) {
        var existing = habit.sortedVersions
        for (index, version) in versions.enumerated() {
            let record: ScheduleVersion
            if index < existing.count {
                record = existing[index]
                // Leave untouched versions exactly as they were.
                if record.value == version { continue }
            } else {
                record = ScheduleVersion()
                context.insert(record)
                record.habit = habit
            }
            record.update(from: version, dayBoundary: settings.dayBoundary)
        }
        if existing.count > versions.count {
            for record in existing[versions.count...] {
                context.delete(record)
            }
            existing.removeLast(existing.count - versions.count)
        }
    }

    /// Changes what a tap does for one habit, from Settings › Logging › Taps by habit (SET-05). It
    /// applies to later taps only.
    func setTap(_ tap: TapBehaviour?, amount: Double? = nil, for habit: Habit) {
        let measure = history(of: habit).rules.currentVersion(today: today).tracking.measure
        habit.tapOverride = tap?.rawValue
        habit.tapAmount = tap == .addAmount ? measure?.tapAmount(amount ?? habit.tapAmount) : nil
        save(changed: habit)
    }

    /// Hides the habit everywhere except Settings › Habits and Statistics history. Reminders stop
    /// (spec 4.9).
    func archive(_ habit: Habit) {
        habit.archivedAt = .now
        habit.archivedReason = "archived"
        save()
        toast = UndoToast(message: String(localized: "\(habit.name) archived"), action: .unarchive(habit.id))
    }

    /// Brings a habit back. The days it spent in Archived become a pause, so they neither grow nor
    /// break its streaks.
    func unarchive(_ habit: Habit) {
        if let archived = habit.archivedOn, archived < today {
            addPause(kind: "archived", to: habit, from: archived, until: today.adding(days: -1))
        }
        habit.archivedAt = nil
        habit.archivedReason = nil
        save()
    }

    /// Deletes the habit and its history (spec 4.9). The caller confirms first (SHT-04).
    func delete(_ habit: Habit) {
        context.delete(habit)
        save()
        feedback.play(.warning, settings: settings)
    }

    /// On the day after its last occurrence, a habit moves to Archived with the label "Ended". Its
    /// history and best streaks stay (FP3).
    func archiveEndedHabits() {
        var changed = false
        for habit in allHabits() where habit.isActive {
            if let last = habit.rules.lastDay, last < today {
                habit.archivedAt = .now
                habit.archivedReason = "ended"
                changed = true
            }
        }
        if changed { save() }
    }

    /// Restarts a habit that ended, from the edit sheet with a new start date (FP3). Its history and
    /// best streaks stay: the time since it ended becomes a pause, and the new schedule applies from
    /// the new start.
    func restart(_ habit: Habit, from draft: HabitDraft) {
        let oldStart = habit.startDay
        var rules = habit.rules
        let ended = rules.lastDay ?? today
        // "Ends after N times" counts from the new start, so it is stored as the date that gives.
        var end = draft.end
        if case .afterOccurrences = end { end = draft.rules.lastDay.map { .onDate($0) } ?? .never }
        if ended.adding(days: 1) < draft.start {
            addPause(kind: "archived", to: habit, from: ended.adding(days: 1), until: draft.start.adding(days: -1))
        }
        apply(draft, to: habit)
        habit.startDay = min(oldStart, draft.start.number)
        habit.setEnd(end)
        rules.apply(draft.version(effectiveFrom: draft.start), today: draft.start)
        replaceVersions(of: habit, with: rules.versions)
        habit.archivedAt = nil
        habit.archivedReason = nil
        save()
    }

    /// Saves a new order from Settings › Habits. Habits not in the list keep their place after it.
    func reorder(_ ordered: [Habit]) {
        let rest = allHabits().filter { habit in !ordered.contains { $0.id == habit.id } }
        for (index, habit) in (ordered + rest).enumerated() where habit.sortOrder != index {
            habit.sortOrder = index
        }
        save()
    }

    // MARK: Pausing (spec 4.12)

    private func addPause(kind: String, to habit: Habit?, from start: LocalDay, until end: LocalDay?) {
        let pause = Pause()
        pause.startDay = start.number
        pause.endDay = end?.number
        pause.kind = kind
        context.insert(pause)
        pause.habit = habit
    }

    /// Ends a pause so that today is due again. One that hasn't started, or started today, is removed.
    private func end(_ pause: Pause) {
        if pause.startDay >= today.number {
            context.delete(pause)
        } else {
            pause.endDay = today.adding(days: -1).number
        }
    }

    private func isUnfinished(_ pause: Pause) -> Bool {
        (pause.endDay ?? Int.max) >= today.number
    }

    /// Pauses a habit from `start` until `end` (inclusive), or until the user resumes it when
    /// `end` is nil (PAU-01). While paused it isn't due, has no reminders and its streaks neither
    /// grow nor break (PAU-02, OCC-01).
    func pause(_ habit: Habit, from start: LocalDay, until end: LocalDay?) {
        // A new pause replaces any pause of the habit's own that hasn't finished yet.
        for pause in habit.pauses ?? [] where pause.kind == "habit" && isUnfinished(pause) {
            self.end(pause)
        }
        addPause(kind: "habit", to: habit, from: start, until: end)
        save()
    }

    /// Ends a pause now (PAU-03): the habit is due again from today.
    func resume(_ habit: Habit) {
        for pause in habit.pauses ?? [] where isUnfinished(pause) {
            self.end(pause)
        }
        save()
    }

    // MARK: Holiday mode (spec 4.17, SET-02)

    /// The holiday that is on or coming up, or nil. It has one record of its own with the dates, and
    /// one pause for each habit that isn't kept going.
    var holiday: Pause? {
        _ = revision
        let descriptor = FetchDescriptor<Pause>(predicate: #Predicate { $0.kind == "holiday" })
        return ((try? context.fetch(descriptor)) ?? []).first { $0.habit == nil && isUnfinished($0) }
    }

    /// Whether a habit stays due during the current or coming holiday.
    func keepsGoing(_ habit: Habit) -> Bool {
        holidayPause(of: habit) == nil
    }

    private func holidayPause(of habit: Habit) -> Pause? {
        (habit.pauses ?? []).first { $0.kind == "holiday" && isUnfinished($0) }
    }

    /// Turns Holiday mode on, or changes its dates or which habits keep going. A holiday that has
    /// already started keeps its start.
    func setHoliday(from start: LocalDay, until end: LocalDay, keepGoing: Set<UUID>) {
        let current = holiday
        let started = current.map { $0.startDay < today.number } ?? false
        let first = started ? LocalDay(number: current!.startDay) : max(start, today)
        let last = max(end, first, today)
        if let current {
            current.startDay = first.number
            current.endDay = last.number
        } else {
            addPause(kind: "holiday", to: nil, from: first, until: last)
        }
        for habit in allHabits() where habit.isActive {
            let pause = holidayPause(of: habit)
            if keepGoing.contains(habit.id) {
                if let pause { self.end(pause) }
            } else if let pause {
                if pause.startDay >= today.number { pause.startDay = max(first, today).number }
                pause.endDay = last.number
            } else {
                addPause(kind: "holiday", to: habit, from: max(first, today), until: last)
            }
        }
        save()
    }

    /// Ends the holiday now: every habit is due again from today.
    func endHoliday() {
        for habit in allHabits() {
            if let pause = holidayPause(of: habit) { self.end(pause) }
        }
        if let holiday { self.end(holiday) }
        save()
    }

    // MARK: Logging

    /// Runs what a tap or swipe on a row decided (spec 4.4), then plays the feedback for it (3.6).
    func perform(_ command: RowCommand, on habit: Habit, day: LocalDay, slot: WallClockTime?? = nil, source: LogSource = .app) {
        guard LoggingWindow.canLog(day, today: today) else {
            showOldDayMessage()
            return
        }
        guard !habit.isImported(day) else {
            showImportedDayMessage()
            return
        }
        if command == .undoLatest {
            undoLatestEntry(of: habit, day: day, slot: slot)
            return
        }
        let before = snapshot(habit, day: day)
        let action = UUID()
        switch command {
        case .markSlot(let slot):
            addLog(to: habit, day: day, kind: .slotDone, slot: slot, source: source, action: action)
        case .unmarkSlot(let slot):
            removeDone(slot: slot, of: habit, day: day)
        case .logRemaining(let amount):
            addLog(to: habit, day: day, kind: .markComplete, amount: amount, source: source, action: action)
        case .addAmount(let amount):
            addLog(to: habit, day: day, kind: .amount, amount: amount, source: source, action: action)
        case .undoCompletion:
            for log in habit.logs(on: day) where log.kind == LogKind.markComplete.rawValue {
                context.delete(log)
            }
        case .openLog, .undoLatest, .none:
            return
        }
        save(changed: habit)
        switch command {
        case .unmarkSlot, .undoCompletion:
            undone()
        case .addAmount(let amount):
            completed(habit, day: day, slot: slot, before: before, action: action, source: source, added: amount)
        default:
            completed(habit, day: day, slot: slot, before: before, action: action, source: source)
        }
    }

    /// Saves the log screen (LOG-04, LOG-06). The difference between the new and old total is
    /// written as one log, so edits made on two devices merge correctly.
    func saveLog(for habit: Habit, day: LocalDay, newTotal: Double?, done: Bool?, slot: WallClockTime?, note: String) {
        guard LoggingWindow.canLog(day, today: today) else {
            showOldDayMessage()
            return
        }
        guard !habit.isImported(day) else {
            showImportedDayMessage()
            return
        }
        let action = UUID()
        let before = snapshot(habit, day: day)
        let progressBefore = before.history.progress(on: day)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var noteSaved = trimmedNote.isEmpty || trimmedNote == latestNote(of: habit, day: day)
        var changedProgress = false

        if let newTotal {
            let delta = Amount.rounded(newTotal - progressBefore.total)
            if delta != 0 {
                addLog(to: habit, day: day, kind: .amount, amount: delta, note: noteSaved ? "" : trimmedNote, action: action)
                noteSaved = true
                changedProgress = true
            }
        }
        var undid = false
        if let done {
            let wasDone = progressBefore.isDone(slot: slot) || progressBefore.isComplete
            if done && !wasDone {
                addLog(to: habit, day: day, kind: .slotDone, slot: slot, note: noteSaved ? "" : trimmedNote, action: action)
                noteSaved = true
                changedProgress = true
            } else if !done && wasDone {
                removeDone(slot: slot, of: habit, day: day)
                for log in habit.logs(on: day) where log.kind == LogKind.markComplete.rawValue {
                    context.delete(log)
                }
                undid = true
            }
        }
        if !noteSaved {
            addLog(to: habit, day: day, kind: .noteOnly, note: trimmedNote, action: action)
        }
        save(changed: habit)

        if undid {
            undone()
        } else if changedProgress {
            // LOG-05: saving plays the feedback for the new outcome.
            completed(habit, day: day, slot: .some(slot), before: before, action: action, source: .app)
        } else {
            onChange()
        }
    }

    /// The newest note logged for the occurrence, shown in the log screen.
    func latestNote(of habit: Habit, day: LocalDay) -> String {
        habit.logs(on: day)
            .filter { !$0.note.isEmpty }
            .max { $0.loggedAt < $1.loggedAt }?
            .note ?? ""
    }

    /// Whether the occurrence has a "single tap completes" log that a second tap can undo.
    func canUndoCompletion(of habit: Habit, day: LocalDay) -> Bool {
        habit.logs(on: day).contains { $0.kind == LogKind.markComplete.rawValue }
    }

    func undo(_ toast: UndoToast) {
        switch toast.action {
        case .removeLogs(let action):
            let descriptor = FetchDescriptor<CompletionLog>(predicate: #Predicate { $0.actionID == action })
            for log in (try? context.fetch(descriptor)) ?? [] {
                context.delete(log)
            }
            save()
            undone()
        case .unarchive(let id):
            if let habit = habit(id: id) {
                unarchive(habit)
            }
        case .none:
            break
        }
        if self.toast == toast {
            self.toast = nil
        }
    }

    /// Swipe right on a completed row (DV-14): undoes the newest entry, the way Undo on the toast
    /// does. Every log of that entry's action is removed (SYN-01); a note it carried is kept as a
    /// note on its own. On a row for one slot of a simple habit, the newest entry for that slot is
    /// chosen. Returns false when the day has nothing to undo, such as a quota habit whose quota
    /// was met on other days.
    @discardableResult
    func undoLatestEntry(of habit: Habit, day: LocalDay, slot: WallClockTime??) -> Bool {
        guard LoggingWindow.canLog(day, today: today) else {
            showOldDayMessage()
            return true
        }
        guard !habit.isImported(day) else {
            showImportedDayMessage()
            return true
        }
        let entries = habit.logs(on: day).filter { $0.kind != LogKind.noteOnly.rawValue }
        var candidates = entries
        if let slot, case .simple = habit.history.rules.version(on: day).tracking {
            let minutes = slot?.minutesSinceMidnight ?? -1
            let forSlot = entries.filter {
                ($0.kind == LogKind.slotDone.rawValue && $0.slotMinutes == minutes) || $0.kind == LogKind.markComplete.rawValue
            }
            if !forSlot.isEmpty { candidates = forSlot }
        }
        guard let latest = candidates.max(by: { $0.loggedAt < $1.loggedAt }) else { return false }
        let action = latest.actionID
        for log in entries where log.actionID == action {
            if log.note.isEmpty {
                context.delete(log)
            } else {
                log.kind = LogKind.noteOnly.rawValue
                log.amount = 0
            }
        }
        save(changed: habit)
        if toast?.action == .removeLogs(action) {
            toast = nil
        }
        undone()
        return true
    }

    func showOldDayMessage() {
        toast = UndoToast(message: String(localized: "Days older than a week can't be changed."), action: .none)
    }

    /// IMP-20: days imported from Habitify are read-only.
    func showImportedDayMessage() {
        toast = UndoToast(message: String(localized: "Days imported from Habitify can't be changed."), action: .none)
    }

    private func addLog(
        to habit: Habit,
        day: LocalDay,
        kind: LogKind,
        slot: WallClockTime? = nil,
        amount: Double = 0,
        note: String = "",
        source: LogSource = .app,
        action: UUID
    ) {
        let log = CompletionLog()
        log.day = day.number
        log.kind = kind.rawValue
        log.slotMinutes = slot?.minutesSinceMidnight ?? -1
        log.amount = Amount.rounded(amount)
        log.note = note
        log.loggedAt = .now
        log.source = source.rawValue
        log.deviceID = settings.deviceID
        log.actionID = action
        context.insert(log)
        log.habit = habit
    }

    /// Undoes a done slot by removing the logs that marked it (SYN-01). Notes stay.
    private func removeDone(slot: WallClockTime?, of habit: Habit, day: LocalDay) {
        let minutes = slot?.minutesSinceMidnight ?? -1
        var removed = false
        for log in habit.logs(on: day) where log.kind == LogKind.slotDone.rawValue && log.slotMinutes == minutes {
            if log.note.isEmpty {
                context.delete(log)
            } else {
                log.kind = LogKind.noteOnly.rawValue
            }
            removed = true
        }
        if !removed {
            // The slot was done by "mark complete", or by a log for a time that has since changed.
            for log in habit.logs(on: day) where log.kind == LogKind.markComplete.rawValue || log.kind == LogKind.slotDone.rawValue {
                context.delete(log)
                break
            }
        }
    }

    // MARK: Feedback (spec 3.6)

    /// What feedback needs to know before a log.
    private struct Snapshot {
        let history: HabitHistory
        let state: ProgressState
        let streaks: StreakSummary
        let perfectDay: Bool
    }

    private func snapshot(_ habit: Habit, day: LocalDay) -> Snapshot {
        let history = self.history(of: habit)
        return Snapshot(
            history: history,
            state: history.displayState(on: day),
            streaks: history.streaks(today: today),
            perfectDay: day == today && isPerfectDay(today)
        )
    }

    /// Whether every habit due today is complete (PRF-02). Quota habits don't count (PRF-05).
    func isPerfectDay(_ day: LocalDay) -> Bool { perfectDayHabits(day) != nil }

    /// How many habits were due on a perfect day, or nil when the day isn't one.
    private func perfectDayHabits(_ day: LocalDay) -> Int? {
        let habits = allHabits()
        let histories = self.histories(of: habits)
        let plan = DayPlanner.plan(day: day, today: today, habits: habits.map { $0.planned(from: histories[$0.id]!) }, dayStart: settings.dayBoundary)
        return DayScore.isPerfect(plan.due.map { histories[$0]?.progress(on: day).openOutcome }) ? plan.due.count : nil
    }

    /// Queues the perfect day celebration, if today is perfect (PRF-06).
    ///
    /// - Parameter silently: Counts today as celebrated without showing anything.
    private func celebratePerfectDay(silently: Bool = false) {
        guard let count = perfectDayHabits(today) else { return }
        settings.perfectDayShown = today.number
        if !silently { celebrations.append(.perfectDay(habits: count)) }
    }

    /// After a log: decides and plays the feedback, shows the toast, and records a milestone.
    private func completed(_ habit: Habit, day: LocalDay, slot: WallClockTime??, before: Snapshot, action: UUID, source: LogSource, added: Double? = nil) {
        let after = self.history(of: habit)
        let afterState = after.displayState(on: day)
        let afterStreaks = after.streaks(today: today)
        completionCount += 1
        defer { onChange() }
        // Every source sends signals (TRG-05).
        checkTriggers(habit, day: day, before: before.history)

        // Every time a log reaches a milestone it counts, also when a habit was undone and done again (MIL-06).
        let milestone = Milestones.reached(before: before.streaks.currentPerfect, after: afterStreaks.currentPerfect)
        let makesPerfectDay = day == today && !before.perfectDay && isPerfectDay(today)

        // FBK-02: completions from a notification, widget or Shortcut play no sound or animation.
        // What they reach is celebrated the next time the app opens (MIL-05), even if it was before.
        guard source == .app else {
            if let milestone, let start = afterStreaks.currentPerfectStart { forgetShown(habit, value: milestone, start: start) }
            if makesPerfectDay { settings.perfectDayShown = nil }
            return
        }

        if afterState == .complete || afterState == .partial {
            toast = UndoToast(message: String(localized: "\(habit.name) done"), action: .removeLogs(action))
            if afterState == .partial && before.state != .partial {
                toast = UndoToast(message: String(localized: "\(habit.name) logged"), action: .removeLogs(action))
            }
        }

        // DV-15: a tap that adds an amount says how much, and Undo removes only that tap.
        if let added, let measure = after.rules.version(on: day).tracking.measure {
            toast = UndoToast(message: Wording.tapAdded(added, measure: measure, habit: habit.name), action: .removeLogs(action))
        }

        let version = after.rules.version(on: day)
        let now = settings.clock.wallClock(at: .now).time
        let early = day == today && !version.isAnyTime && afterState == .complete
            && FeedbackRules.isEarly(slots: version.slots, doneBefore: before.history.progress(on: day).doneSlots, now: now, dayStart: settings.dayBoundary)
        let decision = FeedbackRules.decide(
            isPastDay: day < today,
            before: before.state,
            after: afterState,
            milestone: milestone,
            perfectDayBefore: before.perfectDay,
            perfectDayAfter: before.perfectDay || makesPerfectDay,
            early: early
        )
        switch decision {
        case .tick:
            feedback.play(.selection, settings: settings)
        case .moment(.perfectDay):
            // The full screen plays the sound and the haptics, in time with its own dots (PRF-06).
            feedback.play(.selection, settings: settings)
            lastFeedback = FeedbackEvent(habitID: habit.id, day: day, slot: slot, moment: .normal)
        case .moment(let moment):
            feedback.play(.moment(moment), settings: settings)
            lastFeedback = FeedbackEvent(habitID: habit.id, day: day, slot: slot, moment: moment == .milestone ? .normal : moment)
            if moment == .milestone, let value = milestone, let start = afterStreaks.currentPerfectStart {
                recordShown(habit, upTo: value, start: start)
                celebrations.append(Celebration(
                    habitName: habit.name,
                    value: value,
                    unit: after.streakUnit(today: today),
                    isBest: afterStreaks.currentPerfect >= afterStreaks.bestPerfect && afterStreaks.bestPerfect > before.streaks.bestPerfect,
                    whileAway: false
                ))
            }
        }
        // A streak milestone comes first, and the perfect day follows it.
        if makesPerfectDay { celebratePerfectDay() }
    }

    private func undone() {
        feedback.play(.undo, settings: settings)
        onChange()
    }

    // MARK: Milestones (spec 4.16)

    private func wasShown(_ habit: Habit, value: Int, start: LocalDay) -> Bool {
        (habit.milestonesShown ?? []).contains { $0.value == value && $0.streakStartDay == start.number }
    }

    /// Records a milestone, and every lower one of the same run, as shown (MIL-04).
    private func recordShown(_ habit: Habit, upTo value: Int, start: LocalDay) {
        for milestone in Milestones.values where milestone <= value && !wasShown(habit, value: milestone, start: start) {
            let record = MilestoneShown()
            record.value = milestone
            record.streakStartDay = start.number
            record.shownAt = .now
            context.insert(record)
            record.habit = habit
        }
        save(changed: habit)
    }

    /// Lets a milestone that was reached again outside the app be celebrated again (MIL-06).
    private func forgetShown(_ habit: Habit, value: Int, start: LocalDay) {
        let records = (habit.milestonesShown ?? []).filter { $0.value == value && $0.streakStartDay == start.number }
        guard !records.isEmpty else { return }
        habit.milestonesShown?.removeAll { records.contains($0) }
        for record in records { context.delete(record) }
        save(changed: habit)
    }

    /// Finds milestones reached outside the app, such as from a notification's Done button, and
    /// queues them to be celebrated once: "While you were away: 30 days of Meditate." (MIL-05).
    ///
    /// - Parameter silently: Records them without celebrating, for history that existed before
    ///   milestones were tracked (the first M2 launch) and for test data.
    func checkMilestones(silently: Bool = false) {
        for habit in allHabits() where habit.isActive {
            let history = self.history(of: habit)
            let streaks = history.streaks(today: today)
            guard let value = Milestones.highest(atMost: streaks.currentPerfect),
                  let start = streaks.currentPerfectStart,
                  !wasShown(habit, value: value, start: start) else { continue }
            recordShown(habit, upTo: value, start: start)
            if !silently {
                celebrations.append(Celebration(
                    habitName: habit.name,
                    value: value,
                    unit: history.streakUnit(today: today),
                    isBest: streaks.currentPerfect >= streaks.bestPerfect,
                    whileAway: true
                ))
            }
        }
        // PRF-06: today can have become perfect from a widget, a reminder or a shortcut.
        if settings.perfectDayShown != today.number { celebratePerfectDay(silently: silently) }
    }

    /// Saves, then lets reminders reschedule (NTF-02, EVE-02). Calls close together are merged.
    ///
    /// - Parameter habit: The only habit that changed, or nil when several may have.
    func save(changed habit: Habit? = nil) {
        invalidate(habit)
        do {
            try context.save()
        } catch {
            assertionFailure("Save failed: \(error)")
        }
        if habit == nil { removeTriggersOfDeletedHabits() }
        onChange()
    }

    // MARK: Notifications (spec 5.2)

    /// The Done button on a reminder: logs the slot without opening the app (source:
    /// notification). Measured habits whose tap always completes log the amount still needed.
    func completeFromNotification(habitID: UUID, day: LocalDay, slot: WallClockTime?) {
        guard let habit = habit(id: habitID), LoggingWindow.canLog(day, today: today) else { return }
        let history = self.history(of: habit)
        let version = history.rules.version(on: day)
        let progress = history.progress(on: day)
        switch version.tracking {
        case .simple:
            guard !progress.isDone(slot: slot), !progress.isComplete else { return }
            perform(.markSlot(version.slots.contains(slot) ? slot : progress.nextUndoneSlot(in: version.slots) ?? nil), on: habit, day: day, source: .notification)
        case .measured(let measure):
            let needed = ProgressCalculator.amountStillNeeded(measure: measure, progress: progress)
            guard needed > 0 else { return }
            perform(.logRemaining(needed), on: habit, day: day, source: .notification)
        }
    }
}

// MARK: - Test data

extension HabitStore {
    /// A few habits with a week of history, for the UI tests' screenshots.
    func loadDemoData() {
        let today = self.today
        let start = today.adding(days: -14)
        func make(_ suggestion: HabitSuggestion, times: [WallClockTime]? = nil) -> Habit {
            var draft = suggestion.draft(today: today)
            draft.start = start
            if let times {
                draft.anyTime = times.isEmpty
                draft.times = times
            }
            return create(from: draft)
        }
        let meditate = make(.meditate)
        let water = make(.drinkWater)
        let read = make(.read)
        let walk = make(.walk)
        let stretch = make(.stretch, times: [WallClockTime(hour: 7, minute: 0)!])
        _ = make(.sleepBy11)
        var gym = HabitDraft(today: today)
        gym.name = String(localized: "Gym")
        gym.icon = "sf:dumbbell.fill"
        gym.iconChosen = true
        gym.preset = .timesPerWeek
        gym.quotaTimes = 3
        gym.start = start
        let gymHabit = create(from: gym)
        for offset in 1...6 {
            let day = today.adding(days: -offset)
            demoLog(meditate, day: day, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0))
            demoLog(water, day: day, kind: .amount, amount: Double(4 + offset % 5))
            demoLog(read, day: day, kind: .amount, amount: 20)
            if offset % 2 == 0 {
                demoLog(walk, day: day, kind: .slotDone, slot: WallClockTime(hour: 12, minute: 30))
            }
        }
        demoLog(gymHabit, day: today.adding(days: -1), kind: .slotDone)
        demoLog(meditate, day: today, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0))
        demoLog(stretch, day: today, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0))
        demoLog(water, day: today, kind: .amount, amount: 3)
        settings.userName = "Alex"
        settings.onboardingDone = true
        save()
        checkMilestones(silently: true)
    }

    /// A year and more of history, with streaks, misses, partial days and notes, for the screenshots of
    /// the heat maps and Statistics.
    func loadLongHistory() {
        let today = self.today
        let start = today.adding(days: -400)
        var generator = SeededGenerator(seed: 7)
        for (suggestion, rate) in [(HabitSuggestion.meditate, 0.92), (.read, 0.7), (.walk, 0.8), (.drinkWater, 0.6)] {
            var draft = suggestion.draft(today: today)
            draft.start = start
            let habit = create(from: draft)
            let measure = draft.trackingValue.measure
            let slot = draft.hasTimes ? draft.times[0] : nil
            for offset in 1...400 {
                let day = today.adding(days: -offset)
                // Saturdays go less well, so that there is a worst day.
                let chance = day.weekday == .saturday ? rate - 0.35 : rate
                let done = Double.random(in: 0..<1, using: &generator) < chance
                if let measure {
                    demoLog(habit, day: day, kind: .amount, amount: done ? measure.target : (offset % 3 == 0 ? measure.target / 2 : 1))
                } else if done {
                    demoLog(habit, day: day, kind: .slotDone, slot: slot)
                }
            }
            if suggestion == .meditate {
                addLog(to: habit, day: today.adding(days: -3), kind: .noteOnly, note: String(localized: "Felt calmer after 10 min."), action: UUID())
                addLog(to: habit, day: today.adding(days: -7), kind: .noteOnly, note: String(localized: "Did it on the train."), action: UUID())
            }
        }
        settings.userName = "Alex"
        settings.onboardingDone = true
        save()
        checkMilestones(silently: true)
    }

    private func demoLog(_ habit: Habit, day: LocalDay, kind: LogKind, slot: WallClockTime? = nil, amount: Double = 0) {
        addLog(to: habit, day: day, kind: kind, slot: slot, amount: amount, action: UUID())
    }

    /// A habit that is due tomorrow and not today, for checking Not due today (DV-12).
    func loadNotDueTestHabit() {
        var draft = HabitDraft(today: today)
        draft.name = String(localized: "Not due test")
        draft.start = today.adding(days: -14)
        let habit = create(from: draft)
        habit.versions?.first?.update(
            from: HabitVersion(effectiveFrom: draft.start, frequency: .weekly(on: [today.adding(days: 1).weekday]), times: [], tracking: .simple),
            dayBoundary: .midnight
        )
        save()
    }

    /// A habit one day short of a 7-day perfect streak, for checking the milestone celebration
    /// (M2-10). Completing it today reaches 7 days.
    func loadMilestoneTestHabit() {
        var draft = HabitDraft(today: today)
        draft.name = String(localized: "Milestone test")
        draft.icon = "sf:flag.checkered"
        draft.iconChosen = true
        draft.start = today.adding(days: -6)
        let habit = create(from: draft)
        for offset in 1...6 {
            demoLog(habit, day: today.adding(days: -offset), kind: .slotDone)
        }
        save()
        onChange()
    }

    /// Creates 50 habits with 5 years of history, for the manual speed and scrolling checks
    /// (spec 12.5, M4-11). Runs on a background context and saves once.
    static func loadTestData(container: ModelContainer, today: LocalDay, deviceID: String) async -> Int {
        let task = Task.detached(priority: .userInitiated) { () -> Int in
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let start = today.adding(days: -(5 * 365))
            let existing = (try? context.fetchCount(FetchDescriptor<Habit>())) ?? 0
            var generator = SeededGenerator(seed: 2026)
            let icons = ["sf:drop.fill", "sf:book.fill", "sf:figure.walk", "sf:figure.mind.and.body", "sf:dumbbell.fill",
                         "sf:leaf.fill", "sf:bed.double.fill", "sf:pills.fill", "sf:music.note", "sf:pencil"]
            var logCount = 0
            for index in 0..<50 {
                let habit = Habit(name: "Test habit \(index + 1)", icon: icons[index % icons.count], sortOrder: existing + index, startDay: start.number)
                context.insert(habit)
                let version = ScheduleVersion()
                let frequency: Frequency
                switch index % 5 {
                case 0: frequency = .everyDay
                case 1: frequency = .weekdays
                case 2: frequency = .quota(times: 3, per: .week)
                case 3: frequency = .everyNDays(2)
                default: frequency = .weekly(on: [.monday, .wednesday, .friday])
                }
                let times = index % 3 == 0 ? [] : [WallClockTime(hour: 6 + index % 16, minute: (index * 7) % 4 * 15)!]
                let tracking: Tracking = index % 4 == 1
                    ? .measured(Measure(unitSingular: "page", unitPlural: "pages", target: 20))
                    : .simple
                version.update(from: HabitVersion(effectiveFrom: start, frequency: frequency, times: times, tracking: tracking), dayBoundary: .midnight)
                context.insert(version)
                version.habit = habit
                let rules = HabitRules(start: start, versions: [version.value], weekStart: HabitCalendar.weekStart)
                let rate = 0.55 + Double(index % 9) * 0.05
                var day = start
                while day < today {
                    if (rules.isDue(on: day) || frequency.isQuota) && Double.random(in: 0..<1, using: &generator) < (frequency.isQuota ? 0.45 : rate) {
                        let log = CompletionLog()
                        log.day = day.number
                        if let measure = tracking.measure {
                            log.kind = LogKind.amount.rawValue
                            log.amount = Double.random(in: 0..<1, using: &generator) < 0.8 ? measure.target : 12
                        } else {
                            log.kind = LogKind.slotDone.rawValue
                            log.slotMinutes = times.first?.minutesSinceMidnight ?? -1
                        }
                        log.loggedAt = day.date
                        log.source = "app"
                        log.deviceID = deviceID
                        context.insert(log)
                        log.habit = habit
                        logCount += 1
                    }
                    day = day.adding(days: 1)
                }
            }
            try? context.save()
            return logCount
        }
        return await task.value
    }

    /// Deletes every habit with its history, every pause and every import record, for Delete all data
    /// (SET-01) and the feedback lab.
    func deleteAllHabits() {
        for habit in allHabits() { context.delete(habit) }
        for pause in (try? context.fetch(FetchDescriptor<Pause>())) ?? [] { context.delete(pause) }
        for batch in (try? context.fetch(FetchDescriptor<ImportBatch>())) ?? [] { context.delete(batch) }
        celebrations = []
        toast = nil
        save()
    }
}

/// A small repeatable random number generator, so test data is the same every time.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        // SplitMix64.
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
