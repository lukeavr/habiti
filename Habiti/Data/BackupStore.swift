import Foundation
import HabitiCore
import SwiftData

// Backup and restore (spec 9.7). The file format and its checks are in HabitiCore; this copies the data
// and settings to and from it.

extension HabitStore {
    /// Everything in the app, as a backup (BAK-03).
    func makeBackup(appearance: Appearance) -> Backup {
        let holidays = ((try? context.fetch(FetchDescriptor<Pause>())) ?? []).filter { $0.habit == nil }
        let imports = (try? context.fetch(FetchDescriptor<ImportBatch>())) ?? []
        return Backup(
            createdAt: .now,
            app: BuildInfo.version,
            habits: allHabits().map(Backup.Habit.init),
            holidays: holidays.map(Backup.Pause.init),
            imports: imports.map {
                Backup.Import(
                    id: $0.id, importedAt: $0.importedAt, fileName: $0.fileName, habitCount: $0.habitCount,
                    dayCount: $0.dayCount, changedHabits: $0.changedHabits
                )
            },
            settings: settings.backup(appearance: appearance)
        )
    }

    /// Writes a backup file named with the date to a temporary folder, and returns where it is (BAK-02).
    func writeBackup(appearance: Appearance) async throws -> URL {
        let backup = makeBackup(appearance: appearance)
        let name = Backup.fileName(for: LocalDay(date: .now))
        return try await Task.detached(priority: .userInitiated) {
            let folder = FileManager.default.temporaryDirectory.appending(path: "backup", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: name)
            try backup.data().write(to: url, options: [.atomic, .completeFileProtection])
            return url
        }.value
    }

    /// Replaces every habit, log and setting with those in the backup (BAK-04). The data is saved in one
    /// step, so if that fails, it is left as it was (BAK-05). Records keep their IDs, so restoring the
    /// same file twice gives the same result as once (BAK-06).
    func restore(_ backup: Backup, appearance: Appearance) throws {
        // Nothing may be half saved, so keep SwiftData from saving on its own meanwhile.
        try context.save()
        let autosaves = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosaves }
        do {
            for habit in allHabits() { context.delete(habit) }
            for pause in try context.fetch(FetchDescriptor<Pause>()) { context.delete(pause) }
            for batch in try context.fetch(FetchDescriptor<ImportBatch>()) { context.delete(batch) }
            for habit in backup.habits { insert(habit) }
            for holiday in backup.holidays { context.insert(Pause(holiday)) }
            for record in backup.imports { context.insert(ImportBatch(record)) }
            try context.save()
        } catch {
            context.rollback()
            invalidate()
            throw error
        }
        settings.restore(backup.settings, appearance: appearance)
        celebrations = []
        toast = nil
        invalidate()
        restoreTriggers(backup.settings.triggers ?? [])
        // Milestones reached before the backup aren't celebrated again (BAK-06).
        checkMilestones(silently: true)
        // Reminders are scheduled afresh for the restored habits.
        onChange()
    }

    private func insert(_ saved: Backup.Habit) {
        let habit = Habit(id: saved.id, name: saved.name, icon: saved.icon, sortOrder: saved.sortOrder, startDay: saved.startDay)
        habit.createdAt = saved.createdAt
        habit.endKind = saved.endKind
        habit.endDay = saved.endDay ?? 0
        habit.endCount = saved.endCount ?? 0
        habit.archivedAt = saved.archivedAt
        habit.archivedReason = saved.archivedReason
        habit.colour = saved.colour
        habit.reminderOn = saved.reminderOn
        habit.tapOverride = saved.tap
        habit.tapAmount = saved.tapAmount
        habit.swipeOverride = saved.swipe
        habit.habitifyID = saved.habitifyID
        habit.importBatchID = saved.importBatchID
        habit.ownStartDay = saved.ownStartDay
        context.insert(habit)
        // Set as whole lists: adding years of logs one at a time is slow.
        habit.versions = saved.versions.map(ScheduleVersion.init)
        habit.logs = saved.logs.map(CompletionLog.init)
        habit.pauses = saved.pauses.map(Pause.init)
        habit.milestonesShown = saved.milestones.map(MilestoneShown.init)
    }
}

// MARK: - Records

private extension Backup.Habit {
    init(_ habit: Habit) {
        self.init(
            id: habit.id, name: habit.name, icon: habit.icon, sortOrder: habit.sortOrder, createdAt: habit.createdAt,
            startDay: habit.startDay, endKind: habit.endKind,
            endDay: habit.endKind == "date" ? habit.endDay : nil,
            endCount: habit.endKind == "count" ? habit.endCount : nil,
            archivedAt: habit.archivedAt, archivedReason: habit.archivedReason, colour: habit.colour,
            reminderOn: habit.reminderOn, tap: habit.tapOverride, tapAmount: habit.tapAmount, swipe: habit.swipeOverride,
            habitifyID: habit.habitifyID, importBatchID: habit.importBatchID, ownStartDay: habit.ownStartDay,
            versions: habit.sortedVersions.map(Backup.Version.init),
            logs: (habit.logs ?? []).sorted { ($0.day, $0.loggedAt) < ($1.day, $1.loggedAt) }.map(Backup.Log.init),
            pauses: (habit.pauses ?? []).sorted { $0.startDay < $1.startDay }.map(Backup.Pause.init),
            milestones: (habit.milestonesShown ?? []).sorted { ($0.streakStartDay, $0.value) < ($1.streakStartDay, $1.value) }
                .map { Backup.Milestone(value: $0.value, streakStartDay: $0.streakStartDay, shownAt: $0.shownAt) }
        )
    }
}

private extension Backup.Version {
    init(_ version: ScheduleVersion) {
        self.init(
            from: version.effectiveFromDay, rule: version.rule, times: version.times, tracking: version.trackingKind,
            unitSingular: version.unitSingular, unitPlural: version.unitPlural, target: version.target, step: version.step,
            partialMinimum: version.partialMinimum, dayBoundaryMinutes: version.dayBoundaryMinutes
        )
    }
}

private extension ScheduleVersion {
    convenience init(_ saved: Backup.Version) {
        self.init()
        effectiveFromDay = saved.from
        rule = saved.rule
        times = saved.times
        trackingKind = saved.tracking
        unitSingular = saved.unitSingular
        unitPlural = saved.unitPlural
        target = saved.target
        step = saved.step
        partialMinimum = saved.partialMinimum
        dayBoundaryMinutes = saved.dayBoundaryMinutes
    }
}

private extension Backup.Log {
    init(_ log: CompletionLog) {
        self.init(
            id: log.id, day: log.day, kind: log.kind,
            slotMinutes: log.slotMinutes < 0 ? nil : log.slotMinutes,
            amount: log.amount == 0 ? nil : log.amount,
            note: log.note.isEmpty ? nil : log.note,
            loggedAt: log.loggedAt, source: log.source,
            deviceID: log.deviceID.isEmpty ? nil : log.deviceID,
            actionID: log.actionID, importedStatus: log.importedStatus, importedUnit: log.importedUnit, importBatchID: log.importBatchID
        )
    }
}

private extension CompletionLog {
    convenience init(_ saved: Backup.Log) {
        self.init()
        id = saved.id
        day = saved.day
        kind = saved.kind
        slotMinutes = saved.slotMinutes ?? -1
        amount = saved.amount ?? 0
        note = saved.note ?? ""
        loggedAt = saved.loggedAt
        source = saved.source
        deviceID = saved.deviceID ?? ""
        actionID = saved.actionID
        importedStatus = saved.importedStatus
        importedUnit = saved.importedUnit
        importBatchID = saved.importBatchID
    }
}

private extension Backup.Pause {
    init(_ pause: Pause) {
        self.init(id: pause.id, startDay: pause.startDay, endDay: pause.endDay, kind: pause.kind, createdAt: pause.createdAt)
    }
}

private extension Pause {
    convenience init(_ saved: Backup.Pause) {
        self.init()
        id = saved.id
        startDay = saved.startDay
        endDay = saved.endDay
        kind = saved.kind
        createdAt = saved.createdAt
    }
}

private extension MilestoneShown {
    convenience init(_ saved: Backup.Milestone) {
        self.init()
        value = saved.value
        streakStartDay = saved.streakStartDay
        shownAt = saved.shownAt
    }
}

private extension ImportBatch {
    convenience init(_ saved: Backup.Import) {
        self.init()
        id = saved.id
        importedAt = saved.importedAt
        fileName = saved.fileName
        habitCount = saved.habitCount
        dayCount = saved.dayCount
        changedHabits = saved.changedHabits
    }
}
