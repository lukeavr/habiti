import AppIntents
import HabitiCore
import UniformTypeIdentifiers

// The four actions for Shortcuts and Siri (section 7). They run in the app's own process, in the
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

/// The periods of Get Completion, as Shortcuts lists them (SC-04).
enum CompletionPeriodOption: String, AppEnum {
    case today, yesterday, thisWeek, lastWeek, last7Days, thisMonth, lastMonth, last30Days, last90Days, thisYear, allTime, custom

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    static let caseDisplayRepresentations: [CompletionPeriodOption: DisplayRepresentation] = [
        .today: "Today",
        .yesterday: "Yesterday",
        .thisWeek: "This week",
        .lastWeek: "Last week",
        .last7Days: "Last 7 days",
        .thisMonth: "This month",
        .lastMonth: "Last month",
        .last30Days: "Last 30 days",
        .last90Days: "Last 90 days",
        .thisYear: "This year",
        .allTime: "All time",
        .custom: "Custom dates",
    ]
}

/// The result of Get Completion. It reads as "50%", and each part can be used in later actions.
struct CompletionEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Completion"

    @Property(title: "Percentage") var percentage: Int?
    @Property(title: "Completed") var completed: Int
    @Property(title: "Due") var due: Int

    init() {}

    init(_ completion: Completion) {
        percentage = completion.percentage
        completed = completion.completed
        due = completion.due
    }

    var displayRepresentation: DisplayRepresentation {
        guard let percentage else { return DisplayRepresentation(title: "Nothing was due") }
        return DisplayRepresentation(title: "\(Wording.percent(Double(percentage) / 100))")
    }
}

/// Get Completion.
struct GetCompletionIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Completion"
    static let description = IntentDescription("Gets the percentage of your habits that you completed in a period, such as today or the last 7 days.")

    @Parameter(title: "Period", default: .today) var period: CompletionPeriodOption
    @Parameter(title: "First day", kind: .date) var from: Date?
    @Parameter(title: "Last day", kind: .date) var to: Date?
    @Parameter(title: "Habit", description: "All habits, if you leave it empty.") var habit: HabitEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$period, .equalTo, .custom) {
            Summary("Get completion for \(\.$period) from \(\.$from) to \(\.$to)") { \.$habit }
        } otherwise: {
            Summary("Get completion for \(\.$period)") { \.$habit }
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<CompletionEntity> & ProvidesDialog {
        let result = try await AppEnvironment.shared.store.shortcutCompletion(of: habit?.id, period: chosenPeriod())
        return .result(value: CompletionEntity(result.completion), dialog: "\(result.message)")
    }

    private func chosenPeriod() throws -> CompletionPeriod {
        switch period {
        case .today: return .today
        case .yesterday: return .yesterday
        case .thisWeek: return .thisWeek
        case .lastWeek: return .lastWeek
        case .last7Days: return .last7Days
        case .thisMonth: return .thisMonth
        case .lastMonth: return .lastMonth
        case .last30Days: return .last30Days
        case .last90Days: return .last90Days
        case .thisYear: return .thisYear
        case .allTime: return .allTime
        case .custom:
            guard let from else { throw $from.needsValueError("What is the first day?") }
            guard let to else { throw $to.needsValueError("What is the last day?") }
            return .custom(from: LocalDay(date: from), to: LocalDay(date: to))
        }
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
            intent: GetCompletionIntent(),
            phrases: ["Get my completion in \(.applicationName)", "Get my completion for \(\.$period) in \(.applicationName)"],
            shortTitle: "Get Completion",
            systemImageName: "percent"
        )
        AppShortcut(
            intent: SetBackgroundIntent(),
            phrases: ["Set the \(.applicationName) background"],
            shortTitle: "Set Background",
            systemImageName: "photo.fill"
        )
    }
}
