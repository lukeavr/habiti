import AppIntents
import HabitiCore
import UniformTypeIdentifiers

// The three actions for Shortcuts and Siri (section 7). They run in the app's own process, in the
// background, so they use the same store as the app.

/// A habit, as Shortcuts lists it.
struct HabitEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Habit"
    static let defaultQuery = HabitEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct HabitEntityQuery: EntityStringQuery {
    @MainActor
    private func active() -> [HabitEntity] {
        AppEnvironment.shared.store.allHabits().filter(\.isActive).map { HabitEntity(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [UUID]) async throws -> [HabitEntity] {
        await active().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [HabitEntity] {
        await active().filter { $0.name.localizedStandardContains(string) }
    }

    func suggestedEntities() async throws -> [HabitEntity] {
        await active()
    }
}

/// The result of Get Habit Status and Log Habit: each part can be used in later actions.
struct HabitStatusEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Habit status"

    @Property(title: "Habit") var habit: String
    @Property(title: "State") var state: String
    @Property(title: "Amount") var amount: Double?
    @Property(title: "Target") var target: Double?
    @Property(title: "Unit") var unit: String?
    @Property(title: "Perfect streak") var perfectStreak: Int
    @Property(title: "Partial streak") var partialStreak: Int

    init() {}

    init(_ status: HabitDayStatus) {
        habit = status.habit
        state = status.state
        amount = status.amount
        target = status.target
        unit = status.unit
        perfectStreak = status.perfectStreak
        partialStreak = status.partialStreak
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(habit)", subtitle: "\(state)") }
}

/// Get Habit Status.
struct GetHabitStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Habit Status"
    static let description = IntentDescription("Gets whether a habit is done, the amount logged and its streaks.")

    @Parameter(title: "Habit") var habit: HabitEntity
    @Parameter(title: "Date", description: "Today, if you leave it empty.", kind: .date) var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Get the status of \(\.$habit)") { \.$date }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<HabitStatusEntity> & ProvidesDialog {
        let store = AppEnvironment.shared.store
        let status = try store.shortcutStatus(of: habit.id, on: date.map(LocalDay.init(date:)) ?? store.today)
        let state = status.progress ?? status.state
        return .result(value: HabitStatusEntity(status), dialog: "\(status.habit): \(state). Perfect streak: \(status.streakText).")
    }
}

/// Log Habit.
struct LogHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Habit"
    static let description = IntentDescription("Logs an amount, or marks a habit complete if you give no amount.")

    @Parameter(title: "Habit") var habit: HabitEntity
    @Parameter(title: "Amount", description: "In the habit's own unit. Leave it empty to mark the habit complete.") var amount: Double?
    @Parameter(title: "Date", description: "Today, if you leave it empty. Up to 7 days back.", kind: .date) var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$habit)") {
            \.$amount
            \.$date
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<HabitStatusEntity> & ProvidesDialog {
        let environment = AppEnvironment.shared
        let store = environment.store
        let result = try store.shortcutLog(habit.id, amount: amount, on: date.map(LocalDay.init(date:)) ?? store.today)
        // iOS may pause the app as soon as the action ends, so its reminder is cleared now.
        await environment.finishBackgroundWork()
        return .result(value: HabitStatusEntity(result.status), dialog: "\(result.message)")
    }
}

/// Set Habiti Background (BG-03): takes any image, such as the one from Get Wallpaper, without opening the
/// app.
struct SetBackgroundIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Habiti Background"
    static let description = IntentDescription("Uses an image as Habiti's background. Add it after Get Wallpaper, Select Photos or any action that gives an image.")

    @Parameter(
        title: "Image",
        description: "If there are several, the first is used.",
        supportedContentTypes: [.image],
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var images: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Set Habiti's background to \(\.$images)")
    }

    enum Problem: Error, CustomLocalizedStringResourceConvertible {
        case noImage

        var localizedStringResource: LocalizedStringResource { "That image couldn't be used. Try another one." }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let file = images.first else { throw Problem.noImage }
        let appearance = AppEnvironment.shared.appearance
        do {
            try await appearance.setBackgroundFromShortcut(file.data)
        } catch {
            throw Problem.noImage
        }
        return .result()
    }
}

/// The phrases for Siri, and the actions that Shortcuts shows for Habiti (SC-01).
struct HabitiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogHabitIntent(),
            phrases: ["Log \(\.$habit) in \(.applicationName)", "Log a habit in \(.applicationName)"],
            shortTitle: "Log Habit",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: GetHabitStatusIntent(),
            phrases: ["How's my \(\.$habit) streak in \(.applicationName)?", "Get a habit's status in \(.applicationName)"],
            shortTitle: "Get Habit Status",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: SetBackgroundIntent(),
            phrases: ["Set the \(.applicationName) background"],
            shortTitle: "Set Background",
            systemImageName: "photo.fill"
        )
    }
}
