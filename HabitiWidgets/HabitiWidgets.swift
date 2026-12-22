import AppIntents
import HabitiCore
import SwiftUI
import WidgetKit

/// Habiti's widgets (spec section 6).
@main
struct HabitiWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        StreakWidget()
        WeekWidget()
        MonthWidget()
        YearWidget()
    }
}

// MARK: - Content

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// The streak chosen in the Streak widget: a habit's ID, or nil for Overall.
    var streakID: String?

    var streak: WidgetSnapshot.Streak? {
        snapshot.streaks.first { $0.id == streakID ?? WidgetSnapshot.Streak.overallID } ?? snapshot.streaks.first
    }
}

enum Snapshots {
    /// What the app last wrote. Before the app has run there are no habits (WID-04).
    static func current() -> WidgetSnapshot {
        AppGroup.folder.flatMap(WidgetSnapshot.read) ?? empty
    }

    static let empty = WidgetSnapshot(
        days: [], streaks: [], scoresStart: LocalDay(daysSinceEpoch: 0), scores: [], weekStart: .monday,
        accentLight: RGBColor(red: 0.05, green: 0.58, blue: 0.53), accentDark: RGBColor(red: 0.18, green: 0.83, blue: 0.75)
    )

    /// The widget now, and again at each habit's time and day boundary (WID-01). The app asks for new content
    /// after every change.
    static func timeline(streakID: String? = nil) -> Timeline<SnapshotEntry> {
        let snapshot = current()
        let dates = [Date.now] + snapshot.refreshDates(after: .now).prefix(40)
        return Timeline(entries: dates.map { SnapshotEntry(date: $0, snapshot: snapshot, streakID: streakID) }, policy: .never)
    }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: Snapshots.current()) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: Snapshots.current()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SnapshotEntry>) -> Void) {
        completion(Snapshots.timeline())
    }
}

// MARK: - Widgets

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: SnapshotProvider()) { entry in
            FamilyReader { TodayWidgetView(snapshot: entry.snapshot, date: entry.date, family: $0) }
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.today)
        }
        .configurationDisplayName("Today")
        .description("Your progress, and the habits still to do.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Streak", intent: ChooseStreakIntent.self, provider: StreakProvider()) { entry in
            FamilyReader { StreakWidgetView(streak: entry.streak, snapshot: entry.snapshot, family: $0) }
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.detail(entry.streak?.habitID))
        }
        .configurationDisplayName("Streak")
        .description("The streaks of a habit, or of all of them together.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Week", provider: SnapshotProvider()) { entry in
            WeekWidgetView(snapshot: entry.snapshot, date: entry.date)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.week)
        }
        .configurationDisplayName("Week")
        .description("How each day of this week went.")
        .supportedFamilies([.systemMedium])
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Month", provider: SnapshotProvider()) { entry in
            MonthWidgetView(snapshot: entry.snapshot, date: entry.date)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.month)
        }
        .configurationDisplayName("Month")
        .description("This month as a heat map.")
        .supportedFamilies([.systemLarge])
    }
}

struct YearWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Year", provider: SnapshotProvider()) { entry in
            FamilyReader { YearWidgetView(snapshot: entry.snapshot, date: entry.date, family: $0) }
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.year)
        }
        .configurationDisplayName("Year")
        .description("This year as a heat map.")
        // The tall extra-large size is new on iPhone with iOS 27; iPad has the wide one.
        .supportedFamilies([.systemLarge, .systemExtraLarge, .systemExtraLargePortrait])
    }
}

private struct FamilyReader<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: (WidgetFamily) -> Content

    var body: some View { content(family) }
}

// MARK: - Choosing a habit

/// A habit, or Overall, in the Streak widget's options.
struct StreakChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Streak"
    static let defaultQuery = StreakChoiceQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct StreakChoiceQuery: EntityQuery {
    private var all: [StreakChoice] { Snapshots.current().streaks.map { StreakChoice(id: $0.id, name: $0.name) } }

    func entities(for identifiers: [String]) async throws -> [StreakChoice] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [StreakChoice] { all }
    func defaultResult() async -> StreakChoice? { all.first }
}

struct ChooseStreakIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Streak"
    static let description = IntentDescription("Choose a habit, or Overall for all of them together.")

    @Parameter(title: "Habit") var choice: StreakChoice?
}

struct StreakProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: Snapshots.current()) }

    func snapshot(for configuration: ChooseStreakIntent, in context: Context) async -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: Snapshots.current(), streakID: configuration.choice?.id)
    }

    func timeline(for configuration: ChooseStreakIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        Snapshots.timeline(streakID: configuration.choice?.id)
    }
}
