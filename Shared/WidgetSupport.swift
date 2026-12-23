import AppIntents
import Foundation
import HabitiCore

// Used by both the app and the widget extension.

/// The App Group folder that the app and its widgets share (spec 9, 12.3).
enum AppGroup {
    static let id = "group.io.github.lukeavr.habiti"

    /// Nil when the app isn't signed for the group, as in sideloaded builds, which have no widgets.
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
}

/// The links that open the app from a widget.
enum WidgetLink {
    static let scheme = "habiti"

    static let today = URL(string: "habiti://day")!
    static let week = URL(string: "habiti://week")!
    static let month = URL(string: "habiti://month")!
    static let year = URL(string: "habiti://year")!

    static func log(_ habit: UUID, day: LocalDay) -> URL {
        URL(string: "habiti://log/\(habit.uuidString)/\(day.daysSinceEpoch)")!
    }

    static func detail(_ habit: UUID?) -> URL {
        habit.flatMap { URL(string: "habiti://habit/\($0.uuidString)") } ?? URL(string: "habiti://statistics")!
    }
}

/// A tap on a circle in the Today widget (WID-02). It runs in the app's own process, so it uses the app's
/// store and code, and clears the habit's reminder (RV5).
struct TapHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Tap a habit"
    /// Only for the widget: Shortcuts has Log Habit.
    static let isDiscoverable = false
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Habit") var habitID: String
    @Parameter(title: "Day") var day: Int
    /// Minutes after midnight, or -1 for a row without a time.
    @Parameter(title: "Time") var slot: Int

    init() {}

    init(row: WidgetSnapshot.Row, day: LocalDay) {
        habitID = row.habitID.uuidString
        self.day = day.daysSinceEpoch
        slot = row.slotMinutes ?? -1
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: habitID) {
            await WidgetTaps.handler?(id, LocalDay(daysSinceEpoch: day), slot)
        }
        return .result()
    }
}

/// Where the app says how to handle a tap in a widget. The widget extension leaves it empty.
@MainActor
enum WidgetTaps {
    static var handler: ((UUID, LocalDay, Int) async -> Void)?
}
