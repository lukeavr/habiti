import Foundation
import HabitiCore

/// Exports every habit and log as two CSV files in a zip (spec 9.5).
@MainActor
enum DataExport {
    /// Writes the zip to a temporary folder and returns where it is.
    static func makeZip(store: HabitStore) throws -> URL {
        let files = FileManager.default
        let base = files.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)
        try? files.removeItem(at: base)
        let name = "Habiti export \(LocalDay(date: .now))"
        let folder = base.appending(path: name, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let habits = store.allHabits()
        try Data(habitsCSV(habits, today: store.today).utf8).write(to: folder.appending(path: "habits.csv"))
        try Data(logsCSV(habits).utf8).write(to: folder.appending(path: "logs.csv"))

        // iOS zips a folder when asked to read it "for uploading".
        let zip = base.appending(path: name + ".zip")
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinatorError) { temporary in
            do {
                try files.copyItem(at: temporary, to: zip)
            } catch {
                copyError = error
            }
        }
        if let error = coordinatorError ?? copyError { throw error }
        return zip
    }

    /// One row per habit, with its current settings. Column names and codes stay in English, so files
    /// from different devices match.
    static func habitsCSV(_ habits: [Habit], today: LocalDay) -> String {
        let header = ["Habit", "State", "Starts", "Ends", "Repeats", "Rule", "Times", "Tracking", "Unit", "Unit (plural)", "Target", "Step",
                      "Partial minimum", "Reminder", "Tap", "Swipe", "Habit ID"]
        let rows = habits.map { habit -> [String] in
            let rules = habit.rules
            let version = rules.currentVersion(today: today)
            let measure = version.tracking.measure
            return [
                habit.name,
                habit.isActive ? "active" : habit.archivedReason ?? "archived",
                rules.start.description,
                rules.lastDay?.description ?? "",
                Wording.schedule(version.frequency, cycle: version.cycle),
                RRule.text(for: version.frequency, cycle: version.cycle),
                WallClockTime.listText(version.times),
                measure == nil ? "simple" : "measured",
                measure?.unitSingular ?? "",
                measure?.unitPlural ?? "",
                measure.map { Amount.plainText($0.target) } ?? "",
                measure.map { Amount.plainText($0.step) } ?? "",
                measure.map { Amount.plainText($0.partialMinimum * 100) + "%" } ?? "",
                habit.reminderOn ? "on" : "off",
                habit.tapOverride ?? "default",
                habit.swipeOverride ?? "default",
                habit.id.uuidString,
            ]
        }
        return CSVExport.text(header: header, rows: rows)
    }

    /// One row per log entry, oldest first. The date is the habit's day; the time is when it was
    /// logged, and is empty for days imported from Habitify, which have none.
    static func logsCSV(_ habits: [Habit]) -> String {
        let header = ["Date", "Time", "Habit", "Kind", "Amount", "Unit", "Note", "Source", "Habit ID"]
        let clock = DayClock(timeZone: .current)
        var rows: [(day: Int, at: Date, fields: [String])] = []
        for habit in habits {
            let rules = habit.rules
            for log in habit.logs ?? [] {
                let day = LocalDay(number: log.day)
                let imported = log.kind == LogKind.imported.rawValue
                let hasAmount = imported || log.kind == LogKind.amount.rawValue || log.amount != 0
                let unit = log.importedUnit ?? rules.version(on: day).tracking.measure?.unit(for: log.amount) ?? ""
                rows.append((log.day, log.loggedAt, [
                    day.description,
                    imported ? "" : clock.wallClock(at: log.loggedAt).time.description,
                    habit.name,
                    log.importedStatus.map { "\(log.kind) (\($0))" } ?? log.kind,
                    hasAmount ? Amount.plainText(log.amount) : "",
                    hasAmount ? unit : "",
                    log.note,
                    log.source,
                    habit.id.uuidString,
                ]))
            }
        }
        rows.sort { ($0.day, $0.at) < ($1.day, $1.at) }
        return CSVExport.text(header: header, rows: rows.map(\.fields))
    }
}
