import Foundation
import HabitiCore
import Observation
import SwiftData

/// One habit in the import preview, with the choices the user can change (IMP-03, spec 4.19.3).
struct ImportItem: Identifiable {
    enum Destination: Hashable {
        /// Make a new habit.
        case new
        /// Add the history to a habit already in Habiti with the same name (IMP-19).
        case addToExisting
    }

    /// A habit already in Habiti that this one relates to.
    struct Existing {
        let id: UUID
        let name: String
        let rules: HabitRules
        let logs: [LogEntry]
        let importedDays: Set<LocalDay>
        /// The first day with a log made in Habiti. Habiti's own record wins from there (IMP-25).
        let firstOwnLog: LocalDay?
        /// For a habit made in Habiti, its own start date.
        let ownStart: LocalDay?

        @MainActor
        init(_ habit: Habit, history: HabitHistory) {
            id = habit.id
            name = habit.name
            rules = habit.rules
            logs = history.logsByDay.values.flatMap { $0 }
            let stored = habit.logs ?? []
            importedDays = Set(stored.filter { $0.importBatchID != nil }.map { LocalDay(number: $0.day) })
            firstOwnLog = stored.filter { $0.importBatchID == nil }.map(\.day).min().map { LocalDay(number: $0) }
            ownStart = habit.importBatchID == nil ? LocalDay(number: habit.ownStartDay ?? habit.startDay) : nil
        }
    }

    let source: HabitifyHabit
    let suggestion: HabitifySuggestion
    /// Imported before: matched by its Habitify ID, and only new days are added (IMP-05).
    let known: Existing?
    /// Has the same name as an active habit in Habiti.
    let sameName: Existing?
    let match: HabitifyMatch?

    var included = true
    var destination = Destination.new
    /// The name, tracking, unit, target and schedule of the habit to make.
    var draft: HabitDraft
    /// False until the habit has a target: Habitify doesn't export them, and one with no Completed
    /// days has nothing to suggest (IMP-13).
    var hasTarget: Bool
    /// True while the schedule is still the suggested one.
    var scheduleIsSuggested: Bool { draft.frequency == suggestion.frequency && draft.cycle == nil }

    var id: String { source.id }

    @MainActor
    init(source: HabitifyHabit, known: Existing?, sameName: Existing?, today: LocalDay) {
        self.source = source
        self.known = known
        self.sameName = sameName
        let suggestion = HabitifySuggestion(for: source)
        self.suggestion = suggestion
        let match = sameName.map { HabitifyMatch(suggestion: suggestion, existing: $0.rules, today: today) }
        self.match = match

        var draft = HabitDraft(today: today)
        draft.name = String(source.name.prefix(HabitDraft.maximumNameLength))
        draft.icon = HabitIcon.suggestion(for: source.name)
        draft.iconChosen = true
        draft.start = source.firstDay
        draft.reminderOn = false
        draft.tracking = suggestion.isMeasured ? .measured : .simple
        draft.unitSingular = suggestion.unitSingular
        draft.unitPlural = suggestion.unitPlural
        draft.target = suggestion.target ?? 1
        draft.setSchedule(suggestion.frequency, today: today)
        self.draft = draft
        hasTarget = suggestion.target != nil || !suggestion.isMeasured

        // Adding to the existing habit is the default when the units match, or when Habitify only
        // counted ("rep"), which fits any unit.
        if case .canAdd(let unitDiffers) = match, !unitDiffers || source.unit.lowercased() == "rep" {
            destination = .addToExisting
        }
    }

    /// The habit the history goes to, or nil for a new one.
    var target: Existing? {
        known ?? (destination == .addToExisting ? sameName : nil)
    }

    var canAddToExisting: Bool {
        if case .canAdd = match { return true }
        return false
    }

    var needsTarget: Bool {
        target == nil && draft.tracking == .measured && !hasTarget
    }

    /// Why ✓ is disabled for this habit, or nil.
    var problem: String? {
        guard included, target == nil else { return nil }
        return needsTarget ? String(localized: "Set target") : draft.problem
    }

    /// The rules the imported days are judged by.
    func rules(today: LocalDay) -> HabitRules {
        if let target { return target.rules }
        return HabitifyMerge.newRules(
            rows: source.rows,
            frequency: draft.frequency,
            tracking: draft.trackingValue,
            today: today,
            weekStart: HabitCalendar.weekStart
        )
    }

    func merge(today: LocalDay) -> HabitifyMerge {
        HabitifyMerge(
            adding: source.rows,
            to: rules(today: today),
            importedDays: target?.importedDays ?? [],
            firstOwnLog: target?.firstOwnLog,
            ownStart: target?.ownStart,
            today: today
        )
    }

    /// The history the habit has after the import, for the streak shown in the preview (IMP-13).
    func historyAfter(today: LocalDay) -> HabitHistory {
        let merge = merge(today: today)
        return HabitHistory(rules: merge.rules(from: rules(today: today)), logs: (target?.logs ?? []) + merge.entries)
    }
}

extension HabitDraft {
    /// Fills the schedule fields from a frequency.
    mutating func setSchedule(_ frequency: Frequency, today: LocalDay) {
        preset = SchedulePreset(frequency, cycle: nil)
        switch frequency {
        case .weekly(let days): weekdays = days
        case .quota(let times, _): quotaTimes = times
        case .everyNDays(let n): everyN = n
        case .monthly(let day): monthDay = day
        default: break
        }
        if preset == .custom {
            custom = CustomSchedule(frequency: frequency, cycle: nil, today: today)
        }
    }
}

/// Imports a Habitify export (spec 4.19): reads the file, holds the preview, and saves it.
@MainActor
@Observable
final class HabitifyImporter: Identifiable {
    enum Phase: Equatable {
        case preview
        /// Saving, from 0 to 1.
        case importing(Double)
        case finished(habits: Int, days: Int)
        case failed
    }

    let fileName: String
    let file: HabitifyFile
    var items: [ImportItem]
    private(set) var phase: Phase = .preview

    @ObservationIgnored private let store: HabitStore

    init(fileName: String, file: HabitifyFile, store: HabitStore) {
        self.fileName = fileName
        self.file = file
        self.store = store
        let habits = store.allHabits()
        let today = store.today
        func existing(_ habit: Habit?) -> ImportItem.Existing? {
            habit.map { ImportItem.Existing($0, history: store.history(of: $0)) }
        }
        items = file.habits.map { source in
            let known = habits.first { $0.habitifyID == source.id }
            let sameName = known == nil ? habits.first { $0.isActive && $0.habitifyID == nil && HabitifyMatch.sameName($0.name, source.name) } : nil
            return ImportItem(source: source, known: existing(known), sameName: existing(sameName), today: today)
        }
    }

    /// Reads a file away from the main thread, so a large one doesn't freeze the app (IMP-11).
    static func open(_ url: URL, store: HabitStore) async throws -> HabitifyImporter {
        let today = store.today
        let file = try await Task.detached(priority: .userInitiated) {
            // Files outside the app are only readable between these two calls.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try HabitifyFile.read(Data(contentsOf: url), today: today)
        }.value
        return HabitifyImporter(fileName: url.lastPathComponent, file: file, store: store)
    }

    var included: [ImportItem] { items.filter(\.included) }
    var habitsNeedingTarget: Int { included.filter(\.needsTarget).count }

    var canImport: Bool {
        phase == .preview && !included.isEmpty && included.allSatisfy { $0.problem == nil }
    }

    // MARK: Saving

    /// What the background task needs to save one habit.
    struct Work: Sendable {
        var habitifyID: String
        var unit: String
        /// The existing habit to add to, or nil to make a new one.
        var habitID: UUID?
        var name: String
        var icon: String
        var version: HabitVersion
        var start: LocalDay
        var merge: HabitifyMerge
    }

    /// What an import changed on a habit that already existed, to put back on undo (IMP-27).
    struct ChangedHabit: Codable, Sendable {
        var habitID: UUID
        var startDay: Int
        var habitifyID: String?
        var ownStartDay: Int?
        /// The start of the schedule version the import added, if any.
        var addedVersionDay: Int?
    }

    /// Imports the chosen habits. Everything is saved together, so it either completes or leaves
    /// nothing behind (IMP-04, IMP-27).
    func run() async {
        guard canImport else { return }
        phase = .importing(0)
        let today = store.today
        let work = included.map { item in
            Work(
                habitifyID: item.source.id,
                unit: item.source.unit,
                habitID: item.target?.id,
                name: item.draft.trimmedName,
                icon: item.draft.icon,
                version: item.draft.version(effectiveFrom: item.source.firstDay),
                start: item.source.firstDay,
                merge: item.merge(today: today)
            )
        }
        do {
            let result = try await Self.save(work, fileName: fileName, boundary: store.settings.dayBoundary, deviceID: store.settings.deviceID, container: store.context.container) { [weak self] progress in
                Task { @MainActor in
                    if case .importing(let shown) = self?.phase, progress > shown { self?.phase = .importing(progress) }
                }
            }
            store.invalidate()
            // Milestones already passed in the imported history aren't celebrated (IMP-24).
            store.checkMilestones(silently: true)
            store.onChange()
            phase = .finished(habits: result.habits, days: result.days)
        } catch {
            phase = .failed
        }
    }

    nonisolated private static func save(
        _ work: [Work],
        fileName: String,
        boundary: WallClockTime,
        deviceID: String,
        container: ModelContainer,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> (habits: Int, days: Int) {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let batch = ImportBatch()
            batch.fileName = fileName
            var changed: [ChangedHabit] = []
            let total = max(work.reduce(0) { $0 + $1.merge.entries.count }, 1)
            var saved = 0
            var habitCount = 0
            var nextOrder = ((try context.fetch(FetchDescriptor<Habit>())).map(\.sortOrder).max() ?? -1) + 1

            for item in work {
                let habit: Habit
                if let id = item.habitID {
                    // Nothing new for this habit: leave it alone.
                    guard !item.merge.entries.isEmpty else { continue }
                    guard let existing = try context.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })).first else { continue }
                    habit = existing
                    changed.append(ChangedHabit(
                        habitID: id,
                        startDay: habit.startDay,
                        habitifyID: habit.habitifyID,
                        ownStartDay: habit.ownStartDay,
                        addedVersionDay: item.merge.addedVersion?.effectiveFrom.number
                    ))
                    if let start = item.merge.newStart, let version = item.merge.addedVersion {
                        if habit.importBatchID == nil && habit.ownStartDay == nil { habit.ownStartDay = habit.startDay }
                        habit.startDay = start.number
                        let record = ScheduleVersion()
                        record.update(from: version, dayBoundary: boundary)
                        context.insert(record)
                        record.habit = habit
                    }
                } else {
                    habit = Habit(name: item.name, icon: item.icon, sortOrder: nextOrder, startDay: item.start.number)
                    nextOrder += 1
                    habit.reminderOn = false
                    habit.importBatchID = batch.id
                    context.insert(habit)
                    let record = ScheduleVersion()
                    record.update(from: item.version, dayBoundary: boundary)
                    context.insert(record)
                    record.habit = habit
                }
                habit.habitifyID = item.habitifyID
                habitCount += 1

                for entry in item.merge.entries {
                    let log = CompletionLog()
                    log.day = entry.day.number
                    log.kind = entry.kind.rawValue
                    log.slotMinutes = entry.slot?.minutesSinceMidnight ?? -1
                    log.amount = entry.amount
                    log.loggedAt = entry.kind == .imported ? entry.day.date : .now
                    log.source = LogSource.import.rawValue
                    log.deviceID = deviceID
                    log.importedStatus = entry.importedStatus?.rawValue
                    log.importedUnit = item.unit
                    log.importBatchID = batch.id
                    context.insert(log)
                    log.habit = habit
                    saved += 1
                    if saved.isMultiple(of: 100) { progress(Double(saved) / Double(total) * 0.9) }
                }
            }

            // Importing the same file again adds nothing, so there is nothing to undo either.
            if habitCount > 0 {
                batch.habitCount = habitCount
                batch.dayCount = saved
                batch.changedHabits = try JSONEncoder().encode(changed)
                context.insert(batch)
                try context.save()
            }
            return (habitCount, saved)
        }.value
    }
}

extension HabitStore {
    /// The newest import, which Undo last import takes back.
    var lastImport: ImportBatch? {
        _ = revision
        var descriptor = FetchDescriptor<ImportBatch>(sortBy: [SortDescriptor(\.importedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Removes every habit and log the last import added, and puts back the start date of habits it
    /// added history to (IMP-06, IMP-27).
    func undoLastImport() {
        guard let batch = lastImport else { return }
        let id: UUID? = batch.id
        for habit in allHabits() where habit.importBatchID == batch.id {
            context.delete(habit)
        }
        for log in (try? context.fetch(FetchDescriptor<CompletionLog>(predicate: #Predicate { $0.importBatchID == id }))) ?? [] {
            context.delete(log)
        }
        let changed = batch.changedHabits.flatMap { try? JSONDecoder().decode([HabitifyImporter.ChangedHabit].self, from: $0) } ?? []
        for change in changed {
            guard let habit = habit(id: change.habitID) else { continue }
            if let day = change.addedVersionDay {
                for version in habit.versions ?? [] where version.effectiveFromDay == day { context.delete(version) }
            }
            habit.startDay = change.startDay
            habit.habitifyID = change.habitifyID
            habit.ownStartDay = change.ownStartDay
        }
        context.delete(batch)
        save()
    }
}
