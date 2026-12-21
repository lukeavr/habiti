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

/// Every change to habits and logs goes through here, so the app, and later widgets,
/// notifications and Shortcuts, run the same code (WID-02).
@MainActor
@Observable
final class HabitStore {
    let context: ModelContext
    let settings: AppSettings

    /// The toast currently shown, if any.
    var toast: UndoToast?
    /// Goes up by one after each completion, to play the completion haptic.
    private(set) var completionCount = 0
    /// Goes up by one after each undo, to play a lighter haptic.
    private(set) var undoCount = 0

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
    }

    var today: LocalDay { settings.today }

    // MARK: Habits

    func allHabits() -> [Habit] {
        let descriptor = FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)])
        return (try? context.fetch(descriptor)) ?? []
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
        habit.reminderOn = draft.anyTime ? false : draft.reminderOn
        habit.tapOverride = draft.tapOverride?.rawValue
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

    /// Hides the habit everywhere except Settings › Habits and Statistics history (spec 4.9).
    func archive(_ habit: Habit) {
        habit.archivedAt = .now
        habit.archivedReason = "archived"
        save()
        toast = UndoToast(message: String(localized: "\(habit.name) archived"), action: .unarchive(habit.id))
    }

    func unarchive(_ habit: Habit) {
        habit.archivedAt = nil
        habit.archivedReason = nil
        save()
    }

    /// Deletes the habit and its history (spec 4.9). The caller confirms first (SHT-04).
    func delete(_ habit: Habit) {
        context.delete(habit)
        save()
    }

    // MARK: Logging

    /// Runs what a tap or swipe on a row decided (spec 4.4).
    func perform(_ command: RowCommand, on habit: Habit, day: LocalDay) {
        guard LoggingWindow.canLog(day, today: today) else {
            showOldDayMessage()
            return
        }
        let action = UUID()
        switch command {
        case .markSlot(let slot):
            addLog(to: habit, day: day, kind: .slotDone, slot: slot, action: action)
            completed(habit, action: action)
        case .unmarkSlot(let slot):
            removeDone(slot: slot, of: habit, day: day)
        case .logRemaining(let amount):
            addLog(to: habit, day: day, kind: .markComplete, amount: amount, action: action)
            completed(habit, action: action)
        case .undoCompletion:
            for log in habit.logs(on: day) where log.kind == LogKind.markComplete.rawValue {
                context.delete(log)
            }
            undone()
        case .openLog, .none:
            return
        }
        save()
    }

    /// Saves the log screen (LOG-04, LOG-06). The difference between the new and old total is
    /// written as one log, so edits made on two devices merge correctly.
    func saveLog(for habit: Habit, day: LocalDay, newTotal: Double?, done: Bool?, slot: WallClockTime?, note: String) {
        guard LoggingWindow.canLog(day, today: today) else {
            showOldDayMessage()
            return
        }
        let action = UUID()
        let history = habit.history
        let before = history.progress(on: day)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var noteSaved = trimmedNote.isEmpty || trimmedNote == latestNote(of: habit, day: day)

        if let newTotal {
            let delta = Amount.rounded(newTotal - before.total)
            if delta != 0 {
                addLog(to: habit, day: day, kind: .amount, amount: delta, note: noteSaved ? "" : trimmedNote, action: action)
                noteSaved = true
            }
        }
        if let done {
            let wasDone = before.isDone(slot: slot) || before.isComplete
            if done && !wasDone {
                addLog(to: habit, day: day, kind: .slotDone, slot: slot, note: noteSaved ? "" : trimmedNote, action: action)
                noteSaved = true
            } else if !done && wasDone {
                removeDone(slot: slot, of: habit, day: day)
                for log in habit.logs(on: day) where log.kind == LogKind.markComplete.rawValue {
                    context.delete(log)
                }
            }
        }
        if !noteSaved {
            addLog(to: habit, day: day, kind: .noteOnly, note: trimmedNote, action: action)
        }
        save()

        let after = habit.history.progress(on: day)
        if after.isComplete && !before.isComplete {
            completed(habit, action: action)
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
            undone()
        case .unarchive(let id):
            if let habit = allHabits().first(where: { $0.id == id }) {
                unarchive(habit)
            }
        case .none:
            break
        }
        if self.toast == toast {
            self.toast = nil
        }
        save()
    }

    func showOldDayMessage() {
        toast = UndoToast(message: String(localized: "Days older than a week can't be changed."), action: .none)
    }

    private func addLog(
        to habit: Habit,
        day: LocalDay,
        kind: LogKind,
        slot: WallClockTime? = nil,
        amount: Double = 0,
        note: String = "",
        action: UUID
    ) {
        let log = CompletionLog()
        log.day = day.number
        log.kind = kind.rawValue
        log.slotMinutes = slot?.minutesSinceMidnight ?? -1
        log.amount = Amount.rounded(amount)
        log.note = note
        log.loggedAt = .now
        log.source = "app"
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
        undone()
    }

    private func completed(_ habit: Habit, action: UUID) {
        completionCount += 1
        toast = UndoToast(message: String(localized: "\(habit.name) done"), action: .removeLogs(action))
    }

    private func undone() {
        undoCount += 1
    }

    func save() {
        do {
            try context.save()
        } catch {
            assertionFailure("Save failed: \(error)")
        }
    }

    // MARK: Test data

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
        for offset in 1...6 {
            let day = today.adding(days: -offset)
            addLog(to: meditate, day: day, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0), action: UUID())
            addLog(to: water, day: day, kind: .amount, amount: Double(4 + offset % 5), action: UUID())
            addLog(to: read, day: day, kind: .amount, amount: 20, action: UUID())
            if offset % 2 == 0 {
                addLog(to: walk, day: day, kind: .slotDone, slot: WallClockTime(hour: 12, minute: 30), action: UUID())
            }
        }
        addLog(to: meditate, day: today, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0), action: UUID())
        addLog(to: stretch, day: today, kind: .slotDone, slot: WallClockTime(hour: 7, minute: 0), action: UUID())
        addLog(to: water, day: today, kind: .amount, amount: 3, action: UUID())
        settings.userName = "Alex"
        settings.onboardingDone = true
        save()
    }
}
