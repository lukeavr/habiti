import Foundation

/// The contents of a Habiti backup file (spec 9.7): every habit with its history, and the settings.
///
/// The file is JSON. Fields can be added later as long as they are optional, so that a newer Habiti
/// reads older backups; `currentVersion` goes up when an older Habiti could no longer restore the file
/// correctly (BAK-05).
public struct Backup: Sendable, Equatable, Codable {
    public static let formatName = "habiti-backup"
    public static let currentVersion = 1
    public static let fileExtension = "habiti"

    public enum ReadError: Error, Equatable {
        /// The file isn't a Habiti backup.
        case notABackup
        /// It is one, but part of it is missing or unreadable.
        case damaged
        /// It was made by a newer version of Habiti.
        case newerVersion
    }

    public struct Habit: Sendable, Equatable, Codable {
        public var id: UUID
        public var name: String
        public var icon: String
        public var sortOrder: Int
        public var createdAt: Date
        public var startDay: Int
        public var endKind: String
        public var endDay: Int?
        public var endCount: Int?
        public var archivedAt: Date?
        public var archivedReason: String?
        public var colour: String?
        public var reminderOn: Bool
        public var tap: String?
        public var tapAmount: Double?
        public var swipe: String?
        public var habitifyID: String?
        public var importBatchID: UUID?
        public var ownStartDay: Int?
        public var versions: [Version]
        public var logs: [Log]
        public var pauses: [Pause]
        public var milestones: [Milestone]

        public init(
            id: UUID, name: String, icon: String, sortOrder: Int, createdAt: Date, startDay: Int, endKind: String,
            endDay: Int? = nil, endCount: Int? = nil, archivedAt: Date? = nil, archivedReason: String? = nil,
            colour: String? = nil, reminderOn: Bool, tap: String? = nil, tapAmount: Double? = nil, swipe: String? = nil,
            habitifyID: String? = nil, importBatchID: UUID? = nil, ownStartDay: Int? = nil,
            versions: [Version] = [], logs: [Log] = [], pauses: [Pause] = [], milestones: [Milestone] = []
        ) {
            self.id = id
            self.name = name
            self.icon = icon
            self.sortOrder = sortOrder
            self.createdAt = createdAt
            self.startDay = startDay
            self.endKind = endKind
            self.endDay = endDay
            self.endCount = endCount
            self.archivedAt = archivedAt
            self.archivedReason = archivedReason
            self.colour = colour
            self.reminderOn = reminderOn
            self.tap = tap
            self.tapAmount = tapAmount
            self.swipe = swipe
            self.habitifyID = habitifyID
            self.importBatchID = importBatchID
            self.ownStartDay = ownStartDay
            self.versions = versions
            self.logs = logs
            self.pauses = pauses
            self.milestones = milestones
        }
    }

    /// One version of a habit's schedule, times and tracking (spec 3.7).
    public struct Version: Sendable, Equatable, Codable {
        public var from: Int
        public var rule: String
        public var times: String
        public var tracking: String
        public var unitSingular: String
        public var unitPlural: String
        public var target: Double
        public var step: Double
        public var partialMinimum: Double
        public var dayBoundaryMinutes: Int

        public init(
            from: Int, rule: String, times: String, tracking: String, unitSingular: String, unitPlural: String,
            target: Double, step: Double, partialMinimum: Double, dayBoundaryMinutes: Int
        ) {
            self.from = from
            self.rule = rule
            self.times = times
            self.tracking = tracking
            self.unitSingular = unitSingular
            self.unitPlural = unitPlural
            self.target = target
            self.step = step
            self.partialMinimum = partialMinimum
            self.dayBoundaryMinutes = dayBoundaryMinutes
        }
    }

    /// One log entry. Fields that most entries don't use are left out of the file, which keeps years
    /// of history small.
    public struct Log: Sendable, Equatable, Codable {
        public var id: UUID
        public var day: Int
        public var kind: String
        public var slotMinutes: Int?
        public var amount: Double?
        public var note: String?
        public var loggedAt: Date
        public var source: String
        public var deviceID: String?
        public var actionID: UUID
        public var importedStatus: String?
        public var importedUnit: String?
        public var importBatchID: UUID?

        public init(
            id: UUID, day: Int, kind: String, slotMinutes: Int? = nil, amount: Double? = nil, note: String? = nil,
            loggedAt: Date, source: String, deviceID: String? = nil, actionID: UUID, importedStatus: String? = nil,
            importedUnit: String? = nil, importBatchID: UUID? = nil
        ) {
            self.id = id
            self.day = day
            self.kind = kind
            self.slotMinutes = slotMinutes
            self.amount = amount
            self.note = note
            self.loggedAt = loggedAt
            self.source = source
            self.deviceID = deviceID
            self.actionID = actionID
            self.importedStatus = importedStatus
            self.importedUnit = importedUnit
            self.importBatchID = importBatchID
        }
    }

    public struct Pause: Sendable, Equatable, Codable {
        public var id: UUID
        public var startDay: Int
        public var endDay: Int?
        public var kind: String
        public var createdAt: Date

        public init(id: UUID, startDay: Int, endDay: Int? = nil, kind: String, createdAt: Date) {
            self.id = id
            self.startDay = startDay
            self.endDay = endDay
            self.kind = kind
            self.createdAt = createdAt
        }
    }

    /// A milestone that was celebrated, so it isn't celebrated again (BAK-06).
    public struct Milestone: Sendable, Equatable, Codable {
        public var value: Int
        public var streakStartDay: Int
        public var shownAt: Date

        public init(value: Int, streakStartDay: Int, shownAt: Date) {
            self.value = value
            self.streakStartDay = streakStartDay
            self.shownAt = shownAt
        }
    }

    /// An import from Habitify, so that Undo last import still works after a restore.
    public struct Import: Sendable, Equatable, Codable {
        public var id: UUID
        public var importedAt: Date
        public var fileName: String
        public var habitCount: Int
        public var dayCount: Int
        public var changedHabits: Data?

        public init(id: UUID, importedAt: Date, fileName: String, habitCount: Int, dayCount: Int, changedHabits: Data? = nil) {
            self.id = id
            self.importedAt = importedAt
            self.fileName = fileName
            self.habitCount = habitCount
            self.dayCount = dayCount
            self.changedHabits = changedHabits
        }
    }

    /// The settings (BAK-03). Each is optional: one that is missing goes back to its default.
    public struct Settings: Sendable, Equatable, Codable {
        public var userName: String?
        public var weekStart: Weekday?
        public var dayBoundaries: DayBoundaryHistory?
        public var tap: String?
        public var swipe: String?
        public var chips: [String: [Double]]?
        public var timeframe: StatisticsTimeframe?
        public var summaryCards: CardLayout?
        public var habitCards: CardLayout?
        public var haptics: Bool?
        public var sounds: Bool?
        public var soundStyle: String?
        public var eveningSummary: Bool?
        public var eveningSummaryMinutes: Int?
        public var snoozeOptions: [String]?
        public var appearanceMode: String?
        public var accent: String?
        /// The Shortcuts triggers with their texts (TRG-11).
        public var triggers: [ShortcutTrigger]?

        public init() {}
    }

    public var format: String
    public var version: Int
    public var createdAt: Date
    /// The version of Habiti that made the file.
    public var app: String
    /// How many habits and logs the file holds, to notice when some are missing.
    public var habitCount: Int
    public var logCount: Int
    public var habits: [Habit]
    /// Holidays: the records that hold the dates and belong to no habit (SET-02).
    public var holidays: [Pause]
    public var imports: [Import]
    public var settings: Settings

    public init(createdAt: Date, app: String, habits: [Habit], holidays: [Pause], imports: [Import], settings: Settings) {
        format = Self.formatName
        version = Self.currentVersion
        self.createdAt = createdAt
        self.app = app
        habitCount = habits.count
        logCount = habits.reduce(0) { $0 + $1.logs.count }
        self.habits = habits
        self.holidays = holidays
        self.imports = imports
        self.settings = settings
    }

    /// The first and last day with something logged, for the preview (BAK-04).
    public var loggedDays: ClosedRange<LocalDay>? {
        let days = habits.lazy.flatMap(\.logs).map(\.day)
        guard let first = days.min(), let last = days.max() else { return nil }
        return LocalDay(daysSinceEpoch: first)...LocalDay(daysSinceEpoch: last)
    }

    // MARK: Files

    /// "Habiti backup 2026-12-22.habiti" (BAK-02).
    public static func fileName(for day: LocalDay) -> String {
        "Habiti backup \(day).\(fileExtension)"
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    /// Reads and checks a backup (BAK-05).
    public static func read(_ data: Data) throws(ReadError) -> Backup {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else {
            // A backup that was cut short can't be read as JSON, but still names its format.
            throw data.range(of: Data(formatName.utf8)) == nil ? .notABackup : .damaged
        }
        guard header.format == formatName else { throw .notABackup }
        guard header.version <= currentVersion else { throw .newerVersion }
        guard let backup = try? decoder.decode(Backup.self, from: data), backup.isSound else { throw .damaged }
        return backup
    }

    /// Whether everything the file should hold is there, and makes sense.
    private var isSound: Bool {
        let logs = habits.lazy.flatMap(\.logs)
        guard version >= 1, habits.count == habitCount, logs.count == logCount else { return false }
        guard Set(habits.map(\.id)).count == habits.count, Set(logs.map(\.id)).count == logCount else { return false }
        // Within a few thousand years, so that working with the days can't overflow.
        let days = -1_000_000...3_000_000
        func fits(_ pause: Pause) -> Bool { days.contains(pause.startDay) && pause.endDay.map(days.contains) ?? true }
        func fits(_ amount: Double?) -> Bool { abs(amount ?? 0) < 1_000_000_000 }
        return holidays.allSatisfy(fits) && habits.allSatisfy { habit in
            days.contains(habit.startDay)
                && habit.endDay.map(days.contains) ?? true
                && habit.ownStartDay.map(days.contains) ?? true
                && fits(habit.tapAmount)
                && !habit.versions.isEmpty
                && habit.versions.allSatisfy { days.contains($0.from) && RRule.parse($0.rule) != nil && fits($0.target) && fits($0.step) }
                && habit.logs.allSatisfy { days.contains($0.day) && LogKind(rawValue: $0.kind) != nil && fits($0.amount) }
                && habit.pauses.allSatisfy(fits)
                && habit.milestones.allSatisfy { days.contains($0.streakStartDay) }
        }
    }
}
