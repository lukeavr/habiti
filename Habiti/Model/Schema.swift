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

enum HabitiMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [HabitiSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

typealias Habit = HabitiSchemaV1.Habit
typealias ScheduleVersion = HabitiSchemaV1.ScheduleVersion
typealias CompletionLog = HabitiSchemaV1.CompletionLog

enum Persistence {
    /// Creates the on-device store. iCloud sync is switched on in M4; until then, and always in
    /// sideload builds (spec 12.6), data stays on the device.
    @MainActor
    static func makeContainer(inMemory: Bool) -> ModelContainer {
        let schema = Schema(versionedSchema: HabitiSchemaV1.self)
        let configuration = ModelConfiguration(
            "Habiti",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, migrationPlan: HabitiMigrationPlan.self, configurations: configuration)
        } catch {
            fatalError("Could not open the Habiti store: \(error)")
        }
    }
}
