import HabitiCore
import SwiftData
import SwiftUI
import UIKit

/// The Settings sub-pages (spec 4.17).
enum SettingsPage: Hashable {
    case profile
    case habits
    case holiday
    case logging
    case notifications
    case triggers
    case trigger(UUID)
    case addTrigger
    case triggerGuide
    case calendar
    case appearance
    case background
    case haptics
    case sync
    case data
    case about
    case feedbackLab

    /// Whether the page is in the Settings list. The others open from one of those pages.
    var isInList: Bool {
        switch self {
        case .background, .feedbackLab, .trigger, .addTrigger, .triggerGuide: return false
        default: return true
        }
    }
}

/// Settings (spec 4.17): the grouped list of the iOS Settings app, with a summary value on each
/// row. Inside a sub-page, a swipe from the left edge goes back and a swipe anywhere else changes
/// screen, like on the Settings list. The open sub-page is kept while the user visits the other
/// screens, and Settings starts on its list at each app open (NAV-03).
struct SettingsScreen: View {
    @Environment(ShellState.self) private var shell
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(Appearance.self) private var appearance
    @Environment(ReminderScheduler.self) private var reminders
    @Query private var habits: [Habit]

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// The width of the list on iPad. The page beside it has a stronger frosting (BG-09).
    static let listWidth: CGFloat = 360

    /// On iPad the list stays on the left and the page is on the right (IPD-03).
    private var isWide: Bool { horizontalSizeClass == .regular }
    private var widePage: SettingsPage { shell.settingsPage ?? .profile }

    var body: some View {
        @Bindable var shell = shell
        Group {
            if isWide {
                HStack(spacing: 0) {
                    list.frame(width: Self.listWidth)
                    Divider().ignoresSafeArea()
                    NavigationStack(path: $shell.settingsPath) {
                        page(widePage)
                            .background(EdgeOnlyBackSwipe())
                            .navigationDestination(for: SettingsPage.self) { page($0) }
                    }
                    .id(widePage)
                }
            } else {
                NavigationStack(path: $shell.settingsPath) {
                    list
                        // Still set, because it names the back button of the sub-pages.
                        .navigationTitle("Settings")
                        .toolbarVisibility(.hidden, for: .navigationBar)
                        .background(EdgeOnlyBackSwipe())
                        .navigationDestination(for: SettingsPage.self) { page($0) }
                }
            }
        }
        // The same page stays open when an iPad window changes between narrow and wide (IPD-05).
        .onChange(of: isWide) { _, wide in
            if wide {
                shell.settingsPath = NavigationPath()
            } else if let page = shell.settingsPage {
                shell.settingsPath = NavigationPath([page])
            }
        }
        .onChange(of: shell.settingsPath.isEmpty) { _, isEmpty in
            if isEmpty && !isWide { shell.settingsPage = nil }
        }
    }

    private var list: some View {
        HabitiForm(level: .main) {
            Section {
                row(.profile, "Profile", icon: "person.fill", value: settings.userName, id: "profile")
                row(.habits, "Habits", icon: "checklist", value: habits.filter(\.isActive).count.formatted(), id: "habits")
                row(.holiday, "Holiday mode", icon: "beach.umbrella.fill", value: store.holiday == nil ? String(localized: "Off") : String(localized: "On"), id: "holiday")
            }
            Section {
                row(.logging, "Logging", icon: "hand.tap.fill", id: "logging")
                row(.notifications, "Notifications", icon: "bell.badge.fill", value: reminders.permission == .allowed ? String(localized: "On") : String(localized: "Off"), id: "notifications")
                row(.triggers, "Shortcuts triggers", icon: "bolt.fill", value: settings.triggers.countOn == 0 ? String(localized: "Off") : String(localized: "\(settings.triggers.countOn) on"), id: "triggers")
                row(.calendar, "Calendar", icon: "calendar", id: "calendar")
                row(.appearance, "Appearance", icon: "paintpalette.fill", value: appearance.matchesBackground ? String(localized: "Match background") : appearance.preset.title, id: "appearance")
                row(.haptics, "Haptics and sound", icon: "speaker.wave.2.fill", value: settings.soundStyle.title, id: "haptics")
            }
            Section {
                row(.sync, "iCloud sync", icon: "icloud.fill", value: String(localized: "Off"), id: "sync")
                row(.data, "Data", icon: "externaldrive.fill", id: "data")
                row(.about, "About", icon: "info.circle.fill", value: BuildInfo.version, id: "about")
            }
        }
        .clearsTabBar()
        .safeAreaBar(edge: .top) {
            ScreenHeading(title: String(localized: "Settings"), identifier: "settings.header")
        }
    }

    private func page(_ page: SettingsPage) -> some View {
        Group {
            switch page {
            case .profile: ProfilePage()
            case .habits: HabitsSettingsPage()
            case .holiday: HolidayPage()
            case .logging: LoggingPage()
            case .notifications: NotificationSettingsPage()
            case .triggers: TriggersPage()
            case .trigger(let id): TriggerPage(id: id)
            case .addTrigger: AddTriggerPage()
            case .triggerGuide: TriggerGuide()
            case .calendar: CalendarPage()
            case .appearance: AppearancePage()
            case .background: BackgroundPage()
            case .haptics: HapticsSettingsPage()
            case .sync: SyncPage()
            case .data: DataPage()
            case .about: AboutPage()
            case .feedbackLab: FeedbackLab()
            }
        }
        .clearsTabBar()
        .onAppear {
            if !isWide && page.isInList { shell.settingsPage = page }
        }
    }

    @ViewBuilder
    private func row(_ page: SettingsPage, _ title: LocalizedStringKey, icon: String, value: @autoclosure @escaping @MainActor () -> String = "", id: String) -> some View {
        let label = LabeledContent {
            SettingsRowValue(value: value)
        } label: {
            Label(title, systemImage: icon)
        }
        if isWide {
            let isOpen = widePage == page
            Button {
                shell.openSettings(page, isWide: true)
            } label: {
                label.contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .listRowBackground(isOpen ? appearance.accent.opacity(0.18) : appearance.showsWallpaper ? Color.habitiCard : nil)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityIdentifier("settings.\(id)")
        } else {
            NavigationLink(value: page) { label }
                .accessibilityIdentifier("settings.\(id)")
        }
    }
}

/// The value at the end of a row in the Settings list. It reads the value itself, because iOS doesn't always
/// redraw the rows when something changes while the list is off the screen, such as the accent after a
/// shortcut has changed the background.
private struct SettingsRowValue: View {
    let value: @MainActor () -> String

    var body: some View {
        Text(value()).lineLimit(1)
    }
}

/// iOS 26 and later let a swipe right anywhere on a pushed page go back. In Settings that swipe
/// changes screen instead (NAV-03), so this turns the full-page back swipe off for the Settings
/// stack. The standard back swipe from the left edge stays on.
private struct EdgeOnlyBackSwipe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.apply()
    }

    final class Controller: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        func apply() {
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = false
        }
    }
}

/// Settings › Notifications (spec 4.17, Figure 7): snooze options and the evening summary. If iOS
/// notification permission is off, a row explains this and links to iOS Settings.
struct NotificationSettingsPage: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ReminderScheduler.self) private var reminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var settings = settings
        HabitiForm {
            if reminders.permission != .allowed {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Reminders are off.")
                            .font(.headline)
                        Text(reminders.permission == .notAsked
                             ? "Habiti needs your permission to send reminders."
                             : "Turn on notifications for Habiti in iOS Settings.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button(reminders.permission == .notAsked ? "Turn on reminders" : "Open iOS Settings") {
                        if reminders.permission == .notAsked {
                            Task { await reminders.requestPermission() }
                        } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
            }

            Section {
                LabeledContent("Remind me on", value: String(localized: "This device"))
            } footer: {
                Text("Choosing which of your devices reminds you arrives with iCloud sync.")
            }

            Section("Snooze") {
                snoozeToggle(.tenMinutes, "10 minutes")
                snoozeToggle(.oneHour, "1 hour")
                snoozeToggle(.thisEvening, "This evening")
            }

            Section {
                Toggle("Evening summary", isOn: $settings.eveningSummaryOn)
                    .accessibilityIdentifier("settings.eveningSummary")
                if settings.eveningSummaryOn {
                    DatePicker("Time", selection: Binding(
                        get: { settings.eveningSummaryTime.date },
                        set: { settings.eveningSummaryMinutes = WallClockTime(date: $0).minutesSinceMidnight }
                    ), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Evening summary")
            } footer: {
                Text("For example \"2 habits left today.\" Not sent when everything is done.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.snoozeOptions) { reminders.registerCategories(); reminders.refresh() }
        .onChange(of: settings.eveningSummaryOn) { reminders.registerCategories(); reminders.refresh() }
        .onChange(of: settings.eveningSummaryMinutes) { reminders.refresh() }
        .task { await reminders.updatePermission() }
    }

    private func snoozeToggle(_ snooze: ReminderPlanner.Snooze, _ title: LocalizedStringKey) -> some View {
        Toggle(title, isOn: Binding(
            get: { settings.snoozeOptions.contains(snooze) },
            set: { on in
                if on { settings.snoozeOptions.insert(snooze) } else { settings.snoozeOptions.remove(snooze) }
            }
        ))
    }
}

/// Settings › Haptics and sound (spec 4.17, M2-11): haptics on or off (hidden on iPad), sounds on or
/// off, and the sound style with a preview of each, which plays the normal completion with its
/// haptic.
struct HapticsSettingsPage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        HabitiForm {
            Section {
                if FeedbackPlayer.shared.supportsHaptics {
                    Toggle("Haptics", isOn: $settings.hapticsOn)
                }
                Toggle("Sounds", isOn: $settings.soundsOn)
            } footer: {
                Text("Sounds follow the ring/silent switch: when your iPhone is on silent, you feel the haptics only.")
            }

            Section("Sound style") {
                ForEach(SoundStyle.allCases) { style in
                    HStack {
                        Button {
                            settings.soundStyle = style
                            preview(style)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(style.title).foregroundStyle(.primary)
                                    Text(style.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if settings.soundStyle == style {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.habitiAccent)
                                        .fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(settings.soundStyle == style ? .isSelected : [])
                        Button {
                            preview(style)
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Preview \(style.title)"))
                        .accessibilityIdentifier("preview.\(style.rawValue)")
                    }
                }
            }
        }
        .navigationTitle("Haptics and sound")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ style: SoundStyle) {
        // The preview plays even with sounds switched off, so the styles can be compared.
        FeedbackPlayer.shared.playMoment(.normal, style: style, haptics: settings.hapticsOn, sounds: true)
    }
}

/// Settings › About: version and build number (spec 4.17). Tapping the build number seven times
/// opens the hidden feedback lab (FP6).
struct AboutPage: View {
    @Environment(ShellState.self) private var shell
    @State private var taps = 0

    var body: some View {
        HabitiForm {
            Section {
                LabeledContent("Version", value: BuildInfo.version)
                LabeledContent("Build", value: BuildInfo.flavour)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        taps += 1
                        if taps >= 7 {
                            taps = 0
                            shell.settingsPath.append(SettingsPage.feedbackLab)
                        }
                    }
                    .accessibilityIdentifier("about.build")
                    .accessibilityAction(named: Text("Open the feedback lab")) {
                        shell.settingsPath.append(SettingsPage.feedbackLab)
                    }
            }
            Section("Acknowledgements") {
                Text("Habiti uses no third-party code. Its sounds are made by a script in its repository.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
