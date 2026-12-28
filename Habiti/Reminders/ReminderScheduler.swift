import Foundation
import HabitiCore
import Observation
import UIKit
import UserNotifications

/// Schedules Habiti's reminders as local notifications and handles their buttons (spec section 5).
///
/// - The plan comes from `ReminderPlanner` in HabitiCore: the soonest 60 slot reminders plus up to
///   4 evening summaries (NTF-02). It is topped up when the app opens, after every log, and when
///   iOS runs Habiti's background refresh.
/// - Notification IDs are built from habit, date and slot, so rescheduling replaces rather than
///   duplicates (NTF-03).
/// - Done logs the habit without opening the app; Log… opens the log screen; Snooze brings the
///   reminder back later (spec 5.2).
@MainActor
@Observable
final class ReminderScheduler: NSObject {
    enum Permission: Equatable {
        case unknown, notAsked, allowed, denied
    }

    /// Whether iOS lets Habiti show notifications (PRM-01).
    private(set) var permission: Permission = .unknown

    private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private weak var store: HabitStore?
    @ObservationIgnored private weak var shell: ShellState?
    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var signalTask: Task<Void, Never>?

    func attach(store: HabitStore, settings: AppSettings, shell: ShellState) {
        self.store = store
        self.settings = settings
        self.shell = shell
        center.delegate = self
        registerCategories()
    }

    // MARK: Permission (ONB-03, PRM-01)

    func updatePermission() async {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral: permission = .allowed
        case .denied: permission = .denied
        case .notDetermined: permission = .notAsked
        @unknown default: permission = .denied
        }
    }

    /// Shows iOS's own permission prompt. Returns true if reminders are allowed.
    @discardableResult
    func requestPermission() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await updatePermission()
        refresh()
        return granted
    }

    // MARK: Categories and actions (spec 5.2)

    static let doneAction = "done"
    static let logAction = "log"
    static func snoozeAction(_ snooze: ReminderPlanner.Snooze) -> String { "snooze." + snooze.rawValue }

    /// Category IDs: whether the habit's tap completes (Done) or opens the log screen (Log…), and
    /// whether "This evening" is still offered for the slot.
    static func categoryID(opensLog: Bool, evening: Bool) -> String {
        "slot.\(opensLog ? "log" : "done")\(evening ? ".evening" : "")"
    }

    func registerCategories() {
        guard let settings else { return }
        func actions(opensLog: Bool, evening: Bool) -> [UNNotificationAction] {
            var actions = [opensLog
                ? UNNotificationAction(identifier: Self.logAction, title: String(localized: "Log…"), options: [.foreground])
                : UNNotificationAction(identifier: Self.doneAction, title: String(localized: "Done"), options: [])]
            for snooze in ReminderPlanner.Snooze.allCases where settings.snoozeOptions.contains(snooze) {
                if snooze == .thisEvening && (!evening || !settings.eveningSummaryOn) { continue }
                actions.append(UNNotificationAction(identifier: Self.snoozeAction(snooze), title: Self.snoozeTitle(snooze), options: []))
            }
            return actions
        }
        var categories = Set<UNNotificationCategory>()
        for opensLog in [false, true] {
            for evening in [false, true] {
                categories.insert(UNNotificationCategory(
                    identifier: Self.categoryID(opensLog: opensLog, evening: evening),
                    actions: actions(opensLog: opensLog, evening: evening),
                    intentIdentifiers: [],
                    options: []
                ))
            }
        }
        // TRG-07: an automation has to be able to read a signal's title when previews are hidden too.
        categories.insert(UNNotificationCategory(
            identifier: Self.signalPrefix, actions: [], intentIdentifiers: [], options: [.hiddenPreviewsShowTitle]
        ))
        center.setNotificationCategories(categories)
    }

    static func snoozeTitle(_ snooze: ReminderPlanner.Snooze) -> String {
        switch snooze {
        case .tenMinutes: return String(localized: "Snooze 10 minutes")
        case .oneHour: return String(localized: "Snooze 1 hour")
        case .thisEvening: return String(localized: "Snooze until this evening")
        }
    }

    // MARK: Signals for Shortcuts (spec 7.1)

    nonisolated static let signalPrefix = "signal."
    /// How long a signal stays in Notification Centre (TRG-07).
    private static let signalLifetime: TimeInterval = 30

    /// Sends a quiet notification for each trigger, in order, for an automation in Shortcuts to notice. It
    /// has no sound, and the passive level doesn't light up the screen (TRG-07).
    func send(_ triggers: [ShortcutTrigger]) {
        let earlier = signalTask
        signalTask = Task { [center] in
            await earlier?.value
            for trigger in triggers {
                let content = UNMutableNotificationContent()
                content.title = trigger.text
                content.interruptionLevel = .passive
                content.categoryIdentifier = Self.signalPrefix
                content.threadIdentifier = Self.signalPrefix
                // Without permission this fails, and the Settings page says so (TRG-08).
                try? await center.add(UNNotificationRequest(identifier: Self.signalPrefix + UUID().uuidString, content: content, trigger: nil))
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.signalLifetime + 1))
            await self?.clearSignals()
        }
    }

    /// Takes signals out of Notification Centre: after about 30 seconds, or when Habiti runs again if iOS
    /// paused it before then.
    private func clearSignals() async {
        let old = await center.deliveredNotifications()
            .filter { $0.request.identifier.hasPrefix(Self.signalPrefix) && $0.date.timeIntervalSinceNow < -Self.signalLifetime }
            .map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: old)
    }

    // MARK: Scheduling

    /// Reschedules every reminder. Calls close together are merged.
    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.reschedule()
        }
    }

    /// Reschedules now, and waits until iOS has the new plan.
    func reschedule() async {
        guard let store, let settings else { return }
        // Signals go first: iOS may pause Habiti as soon as this ends.
        await signalTask?.value
        await clearSignals()
        await updatePermission()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix("slot.") || $0.hasPrefix("summary.") || $0.hasPrefix("snooze.") }

        // PRM-01: without permission, nothing is scheduled.
        guard permission == .allowed else {
            center.removePendingNotificationRequests(withIdentifiers: ours)
            return
        }

        let habits = store.allHabits()
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        let inputs = habits.map { habit in
            ReminderHabit(id: habit.id, sortOrder: habit.sortOrder, history: store.history(of: habit), reminderOn: habit.reminderOn, isActive: habit.isActive)
        }
        let histories = Dictionary(uniqueKeysWithValues: inputs.map { ($0.id, $0.history) })
        let clock = settings.clock
        let now = Date.now
        let plan = ReminderPlanner.plan(
            habits: inputs,
            now: now,
            clock: clock,
            summaryTime: settings.eveningSummaryOn ? settings.eveningSummaryTime : nil
        )
        let planned = Set(plan.map(\.id))

        // Remove reminders that are no longer planned, and snoozes whose slot is now done (5.4).
        var remove = ours.filter { !$0.hasPrefix("snooze.") && !planned.contains($0) }
        remove += ours.filter { $0.hasPrefix("snooze.") && isDone(slotID: String($0.dropFirst("snooze.".count)), histories: histories) }
        center.removePendingNotificationRequests(withIdentifiers: remove)

        // Auto-clear: delivered reminders for slots that are done now (design section 5).
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        let clear = delivered.filter { id in
            let slotID = id.hasPrefix("snooze.") ? String(id.dropFirst("snooze.".count)) : id
            return slotID.hasPrefix("slot.") && isDone(slotID: slotID, histories: histories)
        }
        center.removeDeliveredNotifications(withIdentifiers: clear)

        for reminder in plan {
            guard let request = makeRequest(reminder, habits: byID, settings: settings) else { continue }
            try? await center.add(request)
        }
    }

    /// Whether the slot a reminder ID names is done, or its habit is gone.
    private func isDone(slotID: String, histories: [UUID: HabitHistory]) -> Bool {
        guard let parsed = Self.parseSlotID(slotID) else { return false }
        guard let history = histories[parsed.habitID] else { return true }
        let progress = history.progress(on: parsed.day)
        return progress.isComplete || progress.isDone(slot: parsed.time)
    }

    /// Reads "slot.<habit>.<yyyy-mm-dd>.<hh:mm>".
    static func parseSlotID(_ id: String) -> (habitID: UUID, day: LocalDay, time: WallClockTime)? {
        let parts = id.split(separator: ".").map(String.init)
        guard parts.count == 4, parts[0] == "slot", let habitID = UUID(uuidString: parts[1]) else { return nil }
        let dateParts = parts[2].split(separator: "-").compactMap { Int($0) }
        let timeParts = parts[3].split(separator: ":").compactMap { Int($0) }
        guard dateParts.count == 3, timeParts.count == 2,
              let day = LocalDay(year: dateParts[0], month: dateParts[1], day: dateParts[2]),
              let time = WallClockTime(hour: timeParts[0], minute: timeParts[1]) else { return nil }
        return (habitID, day, time)
    }

    /// The title of every reminder. Without one, an automation in Shortcuts with a title filter also ran for
    /// reminders, whatever text it looked for (TRG-06).
    static let slotTitle = "Habiti"

    /// A habit name as it is written in a reminder (NTF-08). iOS's spelling dictionaries tell an ordinary word
    /// from a name. The signals for Shortcuts keep the name as it is, because automations look for their text.
    static func inSentence(_ name: String) -> String {
        NameInSentence.text(name) { word in
            let checker = UITextChecker()
            let available = UITextChecker.availableLanguages
            let preferred = Locale.preferredLanguages.map { $0.replacingOccurrences(of: "-", with: "_") }
            let languages = available.filter { language in
                language.hasPrefix("en") || preferred.contains { $0.prefix(2) == language.prefix(2) }
            }
            let range = NSRange(location: 0, length: word.utf16.count)
            return languages.contains {
                checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: $0).location == NSNotFound
            }
        }
    }

    func makeRequest(_ reminder: PlannedReminder, habits: [UUID: Habit], settings: AppSettings) -> UNNotificationRequest? {
        let content = UNMutableNotificationContent()
        switch reminder.kind {
        case .slot(let habitID, let day, let time):
            guard let habit = habits[habitID] else { return nil }
            // NTF-01, NTF-08: "Time to meditate."
            content.title = Self.slotTitle
            content.body = String(localized: "Time to \(Self.inSentence(habit.name)).")
            content.sound = .default
            // NTF-04: grouped per habit in Notification Centre.
            content.threadIdentifier = habitID.uuidString
            content.categoryIdentifier = Self.categoryID(
                opensLog: opensLog(habit, day: day),
                evening: time < settings.eveningSummaryTime
            )
            content.userInfo = ["habit": habitID.uuidString, "day": day.number, "slot": time.minutesSinceMidnight]
        case .summary(_, let left, let ids):
            // EVE-01: "2 habits left today." with up to 3 habit names.
            content.title = String(localized: "\(left) habits left today.")
            content.body = ids.compactMap { habits[$0].map { Self.inSentence($0.name) } }.formatted(.list(type: .and))
            content.sound = .default
            content.threadIdentifier = "summary"
        }
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireAt)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
    }

    /// Habits whose tap doesn't complete them get Log… instead of Done (spec 5.2).
    private func opensLog(_ habit: Habit, day: LocalDay) -> Bool {
        guard let settings else { return false }
        guard habit.rules.version(on: day).tracking.isMeasured else { return false }
        return (habit.tapBehaviour ?? settings.tapDefault) != .alwaysComplete
    }

    #if DEBUG
    /// Sends a reminder a few seconds after the app leaves the screen, for the screen tests that tap one.
    func sendTestReminder() {
        let content = UNMutableNotificationContent()
        content.title = Self.slotTitle
        content.body = "Test reminder"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        center.add(UNNotificationRequest(identifier: "test." + UUID().uuidString, content: content, trigger: trigger))
    }
    #endif

    // MARK: Snooze

    /// When a snoozed reminder comes back, and the category it should use, or nil if the snooze
    /// option no longer applies.
    fileprivate func snoozePlan(_ snooze: ReminderPlanner.Snooze, id: String) -> (interval: TimeInterval, category: String?, id: String)? {
        guard let settings,
              let fireAt = snooze.fireDate(after: .now, clock: settings.clock, summaryTime: settings.eveningSummaryTime) else { return nil }
        let slotID = id.hasPrefix("snooze.") ? String(id.dropFirst("snooze.".count)) : id
        var category: String?
        if let parsed = Self.parseSlotID(slotID), let habit = store?.habit(id: parsed.habitID) {
            // Once snoozed until the evening, "This evening" is no longer offered.
            category = Self.categoryID(
                opensLog: opensLog(habit, day: parsed.day),
                evening: snooze != .thisEvening && WallClockTime(date: fireAt) < settings.eveningSummaryTime
            )
        }
        return (max(fireAt.timeIntervalSinceNow, 1), category, "snooze." + slotID)
    }

    // MARK: Handling a tapped notification

    fileprivate func handle(action: String, habitID: UUID?, dayNumber: Int?, slotMinutes: Int?) async {
        let day = dayNumber.map { LocalDay(number: $0) }
        let slot = slotMinutes.flatMap { WallClockTime(minutes: $0) }
        switch action {
        case Self.doneAction:
            if let habitID, let day {
                store?.completeFromNotification(habitID: habitID, day: day, slot: slot)
            }
            await reschedule()
        case Self.logAction:
            if let habitID, let day {
                shell?.openedFromNotification = true
                shell?.pendingLog = PendingLog(habitID: habitID, day: day, slot: slot)
            }
        case UNNotificationDefaultActionIdentifier:
            // LCH-02: no greeting when the app is opened from a notification.
            shell?.openedFromNotification = true
        default:
            break
        }
    }
}

/// These are the versions with a completion handler on purpose. With the `async` versions, Swift tells iOS
/// that Habiti is done from a background thread. iOS then updates its picture of the app on that thread, and
/// stops the app with "Call must be made on main thread" when a tap on a reminder opens it.
extension ReminderScheduler: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // TRG-07: a signal stays quiet while Habiti is open too.
        completionHandler(notification.request.identifier.hasPrefix(Self.signalPrefix) ? [.list] : [.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        // Neither is used here again after it is handed to the main thread.
        nonisolated(unsafe) let request = response.notification.request
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            await self.respond(to: action, request: request)
            done()
        }
    }

    private func respond(to action: String, request: UNNotificationRequest) async {
        if action.hasPrefix("snooze."), let snooze = ReminderPlanner.Snooze(rawValue: String(action.dropFirst("snooze.".count))) {
            guard let plan = snoozePlan(snooze, id: request.identifier),
                  let copy = request.content.mutableCopy() as? UNMutableNotificationContent else { return }
            if let category = plan.category { copy.categoryIdentifier = category }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: plan.interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: plan.id, content: copy, trigger: trigger))
            return
        }
        let info = request.content.userInfo
        await handle(
            action: action,
            habitID: (info["habit"] as? String).flatMap(UUID.init(uuidString:)),
            dayNumber: info["day"] as? Int,
            slotMinutes: info["slot"] as? Int
        )
    }
}

/// A log screen to open once the app is in front, from a reminder's Log… button.
struct PendingLog: Equatable {
    let habitID: UUID
    let day: LocalDay
    let slot: WallClockTime?
}
