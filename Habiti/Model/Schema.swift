import Foundation
import SwiftData

/// The SwiftData schema, versioned from the first build (spec 9.2), so adding a field later is a
/// routine migration rather than a risky one.
///
/// CloudKit (switched on in M4) has rules that shape every model here: each property has a default
/// value, there are no unique constraints, and every relationship is optional. Duplicates are
/// prevented by the app's own rules (spec 9.3), not by the database.
enum HabitiSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Habit.self, ScheduleVersion.self, CompletionLog.self]
    }

    /// A habit. Its schedule, times and tracking live in `versions` (spec 3.7).
    @Model
    final class Habit {
        var id: UUID = UUID()
        var name: String = ""
        /// "sf:book.fill" for an SF Symbol or "emoji:📚" for an emoji.
        var icon: String = "sf:circle"
        var sortOrder: Int = 0
        var createdAt: Date = Date()
        /// The first day the habit can be due, as days since 1 January 1970.
        var startDay: Int = 0
        /// "never", "date" or "count".
        var endKind: String = "never"
        /// The last day, for endKind "date".
        var endDay: Int = 0
        /// The number of occurrences, for endKind "count".
        var endCount: Int = 0
        /// Set when the habit is archived or has ended.
        var archivedAt: Date?
        /// "archived" or "ended" (FP3).
        var archivedReason: String?
        /// Unused in version 1: habits use the app accent colour (FD1). Kept so per-habit colour can
        /// be added later without a migration.
        var colour: String?
        var reminderOn: Bool = true
        /// A TapBehaviour raw value, or nil to use the app default.
        var tapOverride: String?
        /// A SwipeBehaviour raw value, or nil to use the app default.
        var swipeOverride: String?

        @Relationship(deleteRule: .cascade, inverse: \ScheduleVersion.habit)
        var versions: [ScheduleVersion]? = []

        @Relationship(deleteRule: .cascade, inverse: \CompletionLog.habit)
        var logs: [CompletionLog]? = []

        init(id: UUID = UUID(), name: String, icon: String, sortOrder: Int, startDay: Int) {
            self.id = id
            self.name = name
            self.icon = icon
            self.sortOrder = sortOrder
            self.startDay = startDay
            self.createdAt = Date()
        }
    }

    /// One version of a habit's rules, in force from a day (spec 9.1, "Schedule version").
    @Model
    final class ScheduleVersion {
        var habit: Habit?
        /// The first day this version applies to, as days since 1 January 1970.
        var effectiveFromDay: Int = 0
        /// The schedule as iCalendar RRULE text (SCH-06).
        var rule: String = "FREQ=DAILY"
        /// Times as "07:00,12:30", or empty for Any time.
        var times: String = ""
        /// "simple" or "measured".
        var trackingKind: String = "simple"
        var unitSingular: String = ""
        var unitPlural: String = ""
        var target: Double = 1
        var step: Double = 1
        var partialMinimum: Double = 0.5
        /// The day boundary when this version was saved, in minutes after midnight (DAY-02).
        var dayBoundaryMinutes: Int = 0

        init() {}
    }

    /// One entry in a habit's log (spec 9.1). Logs are only ever added, never edited (SYN-01).
    @Model
    final class CompletionLog {
        var id: UUID = UUID()
        var habit: Habit?
        /// The day of the occurrence, as days since 1 January 1970.
        var day: Int = 0
        /// A LogKind raw value.
        var kind: String = "slotDone"
        /// The slot in minutes after midnight, or -1 for an untimed slot.
        var slotMinutes: Int = -1
        var amount: Double = 0
        var note: String = ""
        var loggedAt: Date = Date()
        /// "app", "notification", "widget" or "shortcut".
        var source: String = "app"
        var deviceID: String = ""
        /// The user action that created this log; undo removes every log of one action.
        var actionID: UUID = UUID()

        init() {}
    }
}

/// Version 2 (M2) adds pauses (spec 4.12) and the record of milestones already celebrated
/// (MIL-04). Both are new entities, so the migration from version 1 is lightweight.
enum HabitiSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Habit.self, ScheduleVersion.self, CompletionLog.self, Pause.self, MilestoneShown.self]
    }

    /// A habit. Its schedule, times and tracking live in `versions` (spec 3.7).
    @Model
    final class Habit {
        var id: UUID = UUID()
        var name: String = ""
        /// "sf:book.fill" for an SF Symbol or "emoji:📚" for an emoji.
        var icon: String = "sf:circle"
        var sortOrder: Int = 0
        var createdAt: Date = Date()
        /// The first day the habit can be due, as days since 1 January 1970.
        var startDay: Int = 0
        /// "never", "date" or "count".
        var endKind: String = "never"
        /// The last day, for endKind "date".
        var endDay: Int = 0
        /// The number of occurrences, for endKind "count".
        var endCount: Int = 0
        /// Set when the habit is archived or has ended.
        var archivedAt: Date?
        /// "archived" or "ended" (FP3).
        var archivedReason: String?
        /// Unused in version 1: habits use the app accent colour (FD1). Kept so per-habit colour can
        /// be added later without a migration.
        var colour: String?
        var reminderOn: Bool = true
        /// A TapBehaviour raw value, or nil to use the app default.
        var tapOverride: String?
        /// A SwipeBehaviour raw value, or nil to use the app default.
        var swipeOverride: String?

        @Relationship(deleteRule: .cascade, inverse: \ScheduleVersion.habit)
        var versions: [ScheduleVersion]? = []

        @Relationship(deleteRule: .cascade, inverse: \CompletionLog.habit)
        var logs: [CompletionLog]? = []

        @Relationship(deleteRule: .cascade, inverse: \Pause.habit)
        var pauses: [Pause]? = []

        @Relationship(deleteRule: .cascade, inverse: \MilestoneShown.habit)
        var milestonesShown: [MilestoneShown]? = []

        init(id: UUID = UUID(), name: String, icon: String, sortOrder: Int, startDay: Int) {
            self.id = id
            self.name = name
            self.icon = icon
            self.sortOrder = sortOrder
            self.startDay = startDay
            self.createdAt = Date()
        }
    }

    /// One version of a habit's rules, in force from a day (spec 9.1, "Schedule version").
    @Model
    final class ScheduleVersion {
        var habit: Habit?
        /// The first day this version applies to, as days since 1 January 1970.
        var effectiveFromDay: Int = 0
        /// The schedule as iCalendar RRULE text (SCH-06).
        var rule: String = "FREQ=DAILY"
        /// Times as "07:00,12:30", or empty for Any time.
        var times: String = ""
        /// "simple" or "measured".
        var trackingKind: String = "simple"
        var unitSingular: String = ""
        var unitPlural: String = ""
        var target: Double = 1
        var step: Double = 1
        var partialMinimum: Double = 0.5
        /// The day boundary when this version was saved, in minutes after midnight (DAY-02).
        var dayBoundaryMinutes: Int = 0

        init() {}
    }

    /// One entry in a habit's log (spec 9.1). Logs are only ever added, never edited (SYN-01).
    @Model
    final class CompletionLog {
        var id: UUID = UUID()
        var habit: Habit?
        /// The day of the occurrence, as days since 1 January 1970.
        var day: Int = 0
        /// A LogKind raw value.
        var kind: String = "slotDone"
        /// The slot in minutes after midnight, or -1 for an untimed slot.
        var slotMinutes: Int = -1
        var amount: Double = 0
        var note: String = ""
        var loggedAt: Date = Date()
        /// "app", "notification", "widget" or "shortcut".
        var source: String = "app"
        var deviceID: String = ""
        /// The user action that created this log; undo removes every log of one action.
        var actionID: UUID = UUID()

        init() {}
    }

    /// A pause for one habit (spec 4.12, 9.1). Holiday mode (M3) adds pauses for every habit.
    @Model
    final class Pause {
        var id: UUID = UUID()
        var habit: Habit?
        /// The first paused day, as days since 1 January 1970.
        var startDay: Int = 0
        /// The last paused day, or nil for "Until I resume".
        var endDay: Int?
        /// "habit" for a pause from the habit menu; "holiday" for Holiday mode (M3).
        var kind: String = "habit"
        var createdAt: Date = Date()

        init() {}
    }

    /// A milestone that has been celebrated (MIL-04 to MIL-06). Stored and synced, so another
    /// device doesn't repeat it, and keyed by the first day of the streak run, so a streak that
    /// breaks and regrows through the same milestone is celebrated again.
    @Model
    final class MilestoneShown {
        var habit: Habit?
        var value: Int = 0
        /// The first day of the perfect run, as days since 1 January 1970.
        var streakStartDay: Int = 0
        var shownAt: Date = Date()

        init() {}
    }
}

/// Version 3 (M3) adds what the Habitify import needs (IMP-26): the Habitify ID and import batch on
/// habits, Habitify's status, unit and the batch on log entries, and a record of each import. Every
/// new field is optional and ImportBatch is a new entity, so the migration is lightweight.
enum HabitiSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Habit.self, ScheduleVersion.self, CompletionLog.self, Pause.self, MilestoneShown.self, ImportBatch.self]
    }

    /// A habit. Its schedule, times and tracking live in `versions` (spec 3.7).
    @Model
    final class Habit {
        var id: UUID = UUID()
        var name: String = ""
        /// "sf:book.fill" for an SF Symbol or "emoji:📚" for an emoji.
        var icon: String = "sf:circle"
        var sortOrder: Int = 0
        var createdAt: Date = Date()
        /// The first day the habit can be due, as days since 1 January 1970.
        var startDay: Int = 0
        /// "never", "date" or "count".
        var endKind: String = "never"
        /// The last day, for endKind "date".
        var endDay: Int = 0
        /// The number of occurrences, for endKind "count".
        var endCount: Int = 0
        /// Set when the habit is archived or has ended.
        var archivedAt: Date?
        /// "archived" or "ended" (FP3).
        var archivedReason: String?
        /// Unused in version 1: habits use the app accent colour (FD1). Kept so per-habit colour can
        /// be added later without a migration.
        var colour: String?
        var reminderOn: Bool = true
        /// A TapBehaviour raw value, or nil to use the app default.
        var tapOverride: String?
        /// A SwipeBehaviour raw value, or nil to use the app default.
        var swipeOverride: String?
        /// Habitify's Habit ID, which matches the habit when a newer export is imported (IMP-25).
        var habitifyID: String?
        /// The import that created the habit, or nil for one made in Habiti.
        var importBatchID: UUID?
        /// For a habit made in Habiti that Habitify history was added to: its own start day, before
        /// the history moved it back (IMP-19).
        var ownStartDay: Int?

        @Relationship(deleteRule: .cascade, inverse: \ScheduleVersion.habit)
        var versions: [ScheduleVersion]? = []

        @Relationship(deleteRule: .cascade, inverse: \CompletionLog.habit)
        var logs: [CompletionLog]? = []

        @Relationship(deleteRule: .cascade, inverse: \Pause.habit)
        var pauses: [Pause]? = []

        @Relationship(deleteRule: .cascade, inverse: \MilestoneShown.habit)
        var milestonesShown: [MilestoneShown]? = []

        init(id: UUID = UUID(), name: String, icon: String, sortOrder: Int, startDay: Int) {
            self.id = id
            self.name = name
            self.icon = icon
            self.sortOrder = sortOrder
            self.startDay = startDay
            self.createdAt = Date()
        }
    }

    /// One version of a habit's rules, in force from a day (spec 9.1, "Schedule version").
    @Model
    final class ScheduleVersion {
        var habit: Habit?
        /// The first day this version applies to, as days since 1 January 1970.
        var effectiveFromDay: Int = 0
        /// The schedule as iCalendar RRULE text (SCH-06).
        var rule: String = "FREQ=DAILY"
        /// Times as "07:00,12:30", or empty for Any time.
        var times: String = ""
        /// "simple" or "measured".
        var trackingKind: String = "simple"
        var unitSingular: String = ""
        var unitPlural: String = ""
        var target: Double = 1
        var step: Double = 1
        var partialMinimum: Double = 0.5
        /// The day boundary when this version was saved, in minutes after midnight (DAY-02).
        var dayBoundaryMinutes: Int = 0

        init() {}
    }

    /// One entry in a habit's log (spec 9.1). Logs are only ever added, never edited (SYN-01).
    @Model
    final class CompletionLog {
        var id: UUID = UUID()
        var habit: Habit?
        /// The day of the occurrence, as days since 1 January 1970.
        var day: Int = 0
        /// A LogKind raw value.
        var kind: String = "slotDone"
        /// The slot in minutes after midnight, or -1 for an untimed slot.
        var slotMinutes: Int = -1
        var amount: Double = 0
        var note: String = ""
        var loggedAt: Date = Date()
        /// "app", "notification", "widget", "shortcut" or "import".
        var source: String = "app"
        var deviceID: String = ""
        /// The user action that created this log; undo removes every log of one action.
        var actionID: UUID = UUID()
        /// For days imported from Habitify: its status (an ImportedStatus raw value) and unit, and
        /// the import that added them (IMP-20, IMP-26).
        var importedStatus: String?
        var importedUnit: String?
        var importBatchID: UUID?

        init() {}
    }

    /// A pause for one habit (spec 4.12, 9.1), or Holiday mode. Holiday mode has one record with no
    /// habit, which holds its dates, and one for each habit it pauses (SET-02).
    @Model
    final class Pause {
        var id: UUID = UUID()
        var habit: Habit?
        /// The first paused day, as days since 1 January 1970.
        var startDay: Int = 0
        /// The last paused day, or nil for "Until I resume".
        var endDay: Int?
        /// "habit" for a pause from the habit menu, "holiday" for Holiday mode, or "archived" for the
        /// time a restored habit spent in Archived.
        var kind: String = "habit"
        var createdAt: Date = Date()

        init() {}
    }

    /// A milestone that has been celebrated (MIL-04 to MIL-06). Stored and synced, so another
    /// device doesn't repeat it, and keyed by the first day of the streak run, so a streak that
    /// breaks and regrows through the same milestone is celebrated again.
    @Model
    final class MilestoneShown {
        var habit: Habit?
        var value: Int = 0
        /// The first day of the perfect run, as days since 1 January 1970.
        var streakStartDay: Int = 0
        var shownAt: Date = Date()

        init() {}
    }

    /// One import from Habitify (IMP-26), so that Undo last import can take it back.
    @Model
    final class ImportBatch {
        var id: UUID = UUID()
        var importedAt: Date = Date()
        var fileName: String = ""
        var habitCount: Int = 0
        var dayCount: Int = 0
        /// The habits that already existed and were changed, as JSON: what to put back on undo.
        var changedHabits: Data?

        init() {}
    }
}

/// Adds the amount a tap adds (spec 9.1, SET-05).
enum HabitiSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Habit.self, ScheduleVersion.self, CompletionLog.self, Pause.self, MilestoneShown.self, ImportBatch.self]
    }

    /// A habit. Its schedule, times and tracking live in `versions` (spec 3.7).
    @Model
    final class Habit {
        var id: UUID = UUID()
        var name: String = ""
        /// "sf:book.fill" for an SF Symbol or "emoji:📚" for an emoji.
        var icon: String = "sf:circle"
        var sortOrder: Int = 0
        var createdAt: Date = Date()
        /// The first day the habit can be due, as days since 1 January 1970.
        var startDay: Int = 0
        /// "never", "date" or "count".
        var endKind: String = "never"
        /// The last day, for endKind "date".
        var endDay: Int = 0
        /// The number of occurrences, for endKind "count".
        var endCount: Int = 0
        /// Set when the habit is archived or has ended.
        var archivedAt: Date?
        /// "archived" or "ended" (FP3).
        var archivedReason: String?
        /// Unused in version 1: habits use the app accent colour (FD1). Kept so per-habit colour can
        /// be added later without a migration.
        var colour: String?
        var reminderOn: Bool = true
        /// A TapBehaviour raw value, or nil to use the app default.
        var tapOverride: String?
        /// The amount one tap adds, when `tapOverride` is "addAmount" (SET-05).
        var tapAmount: Double?
        /// A SwipeBehaviour raw value, or nil to use the app default.
        var swipeOverride: String?
        /// Habitify's Habit ID, which matches the habit when a newer export is imported (IMP-25).
        var habitifyID: String?
        /// The import that created the habit, or nil for one made in Habiti.
        var importBatchID: UUID?
        /// For a habit made in Habiti that Habitify history was added to: its own start day, before
        /// the history moved it back (IMP-19).
        var ownStartDay: Int?

        @Relationship(deleteRule: .cascade, inverse: \ScheduleVersion.habit)
        var versions: [ScheduleVersion]? = []

        @Relationship(deleteRule: .cascade, inverse: \CompletionLog.habit)
        var logs: [CompletionLog]? = []

        @Relationship(deleteRule: .cascade, inverse: \Pause.habit)
        var pauses: [Pause]? = []

        @Relationship(deleteRule: .cascade, inverse: \MilestoneShown.habit)
        var milestonesShown: [MilestoneShown]? = []

        init(id: UUID = UUID(), name: String, icon: String, sortOrder: Int, startDay: Int) {
            self.id = id
            self.name = name
            self.icon = icon
            self.sortOrder = sortOrder
            self.startDay = startDay
            self.createdAt = Date()
        }
    }

    /// One version of a habit's rules, in force from a day (spec 9.1, "Schedule version").
    @Model
    final class ScheduleVersion {
        var habit: Habit?
        /// The first day this version applies to, as days since 1 January 1970.
        var effectiveFromDay: Int = 0
        /// The schedule as iCalendar RRULE text (SCH-06).
        var rule: String = "FREQ=DAILY"
        /// Times as "07:00,12:30", or empty for Any time.
        var times: String = ""
        /// "simple" or "measured".
        var trackingKind: String = "simple"
        var unitSingular: String = ""
        var unitPlural: String = ""
        var target: Double = 1
        var step: Double = 1
        var partialMinimum: Double = 0.5
        /// The day boundary when this version was saved, in minutes after midnight (DAY-02).
        var dayBoundaryMinutes: Int = 0

        init() {}
    }

    /// One entry in a habit's log (spec 9.1). Logs are only ever added, never edited (SYN-01).
    @Model
    final class CompletionLog {
        var id: UUID = UUID()
        var habit: Habit?
        /// The day of the occurrence, as days since 1 January 1970.
        var day: Int = 0
        /// A LogKind raw value.
        var kind: String = "slotDone"
        /// The slot in minutes after midnight, or -1 for an untimed slot.
        var slotMinutes: Int = -1
        var amount: Double = 0
        var note: String = ""
        var loggedAt: Date = Date()
        /// "app", "notification", "widget", "shortcut" or "import".
        var source: String = "app"
        var deviceID: String = ""
        /// The user action that created this log; undo removes every log of one action.
        var actionID: UUID = UUID()
        /// For days imported from Habitify: its status (an ImportedStatus raw value) and unit, and
        /// the import that added them (IMP-20, IMP-26).
        var importedStatus: String?
        var importedUnit: String?
        var importBatchID: UUID?

        init() {}
    }

    /// A pause for one habit (spec 4.12, 9.1), or Holiday mode. Holiday mode has one record with no
    /// habit, which holds its dates, and one for each habit it pauses (SET-02).
    @Model
    final class Pause {
        var id: UUID = UUID()
        var habit: Habit?
        /// The first paused day, as days since 1 January 1970.
        var startDay: Int = 0
        /// The last paused day, or nil for "Until I resume".
        var endDay: Int?
        /// "habit" for a pause from the habit menu, "holiday" for Holiday mode, or "archived" for the
        /// time a restored habit spent in Archived.
        var kind: String = "habit"
        var createdAt: Date = Date()

        init() {}
    }

    /// A milestone that has been celebrated (MIL-04 to MIL-06). Stored and synced, so another
    /// device doesn't repeat it, and keyed by the first day of the streak run, so a streak that
    /// breaks and regrows through the same milestone is celebrated again.
    @Model
    final class MilestoneShown {
        var habit: Habit?
        var value: Int = 0
        /// The first day of the perfect run, as days since 1 January 1970.
        var streakStartDay: Int = 0
        var shownAt: Date = Date()

        init() {}
    }

    /// One import from Habitify (IMP-26), so that Undo last import can take it back.
    @Model
    final class ImportBatch {
        var id: UUID = UUID()
        var importedAt: Date = Date()
        var fileName: String = ""
        var habitCount: Int = 0
        var dayCount: Int = 0
        /// The habits that already existed and were changed, as JSON: what to put back on undo.
        var changedHabits: Data?

        init() {}
    }
}

enum HabitiMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [HabitiSchemaV1.self, HabitiSchemaV2.self, HabitiSchemaV3.self, HabitiSchemaV4.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: HabitiSchemaV1.self, toVersion: HabitiSchemaV2.self),
            .lightweight(fromVersion: HabitiSchemaV2.self, toVersion: HabitiSchemaV3.self),
            .lightweight(fromVersion: HabitiSchemaV3.self, toVersion: HabitiSchemaV4.self),
        ]
    }
}

typealias Habit = HabitiSchemaV4.Habit
typealias ScheduleVersion = HabitiSchemaV4.ScheduleVersion
typealias CompletionLog = HabitiSchemaV4.CompletionLog
typealias Pause = HabitiSchemaV4.Pause
typealias MilestoneShown = HabitiSchemaV4.MilestoneShown
typealias ImportBatch = HabitiSchemaV4.ImportBatch

enum Persistence {
    /// Creates the on-device store. iCloud sync is switched on in M4; until then, and always in
    /// sideload builds (spec 12.6), data stays on the device.
    @MainActor
    static func makeContainer(inMemory: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(
            "Habiti",
            schema: Schema(versionedSchema: HabitiSchemaV4.self),
            isStoredInMemoryOnly: inMemory,
            // Without this, the database would move to the folder shared with the widgets, away from the habits
            // of builds without that folder.
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        do {
            return try open(configuration)
        } catch {
            fatalError("Could not open the Habiti store: \(error)")
        }
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: HabitiSchemaV4.self), migrationPlan: HabitiMigrationPlan.self, configurations: configuration)
    }
}
