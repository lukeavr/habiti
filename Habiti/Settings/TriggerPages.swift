import HabitiCore
import SwiftData
import SwiftUI
import UIKit

/// Settings › Shortcuts triggers (SET-06, spec 7.1): completing a habit, or reaching a percentage of today's
/// habits, sends a quiet notification that an automation in Shortcuts can wait for.
struct TriggersPage: View {
    @Environment(AppSettings.self) private var settings
    @Query private var habits: [Habit]

    var body: some View {
        let byHabit = settings.triggers.all
            .compactMap { trigger in habits.first { $0.id == trigger.habitID }.map { (trigger: trigger, habit: $0) } }
            .sorted { $0.habit.sortOrder < $1.habit.sortOrder }
        let byPercentage = settings.triggers.all
            .compactMap { trigger in trigger.percentage.map { (trigger: trigger, percentage: $0) } }
            .sorted { $0.percentage < $1.percentage }
        HabitiForm {
            NotificationsOffSection()
            if !byHabit.isEmpty {
                Section("Habit completed") {
                    ForEach(byHabit, id: \.trigger.id) { trigger, habit in
                        row(trigger, id: habit.name) {
                            HStack(spacing: 12) {
                                HabitIconView(icon: habit.icon)
                                Text(habit.name)
                            }
                        }
                    }
                }
            }
            if !byPercentage.isEmpty {
                Section("Percentage reached") {
                    ForEach(byPercentage, id: \.trigger.id) { trigger, percentage in
                        row(trigger, id: "\(percentage)") { Text(Wording.todayReached(percentage)) }
                    }
                }
            }
            Section {
                NavigationLink("Add trigger", value: SettingsPage.addTrigger)
                    .foregroundStyle(Color.habitiAccent)
                    .accessibilityIdentifier("triggers.add")
                NavigationLink("How to set up in Shortcuts", value: SettingsPage.triggerGuide)
                    .accessibilityIdentifier("triggers.guide")
            } footer: {
                Text("Each trigger sends a quiet notification that an automation in Shortcuts can watch for. Set up one automation for each trigger.")
            }
        }
        .navigationTitle("Shortcuts triggers")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ trigger: ShortcutTrigger, id: String, @ViewBuilder label: () -> some View) -> some View {
        let label = label()
        return NavigationLink(value: SettingsPage.trigger(trigger.id)) {
            LabeledContent {
                Text(trigger.isOn ? "On" : "Off")
            } label: {
                label
            }
        }
        .accessibilityIdentifier("trigger.\(id)")
    }
}

/// Signals need permission for notifications (TRG-08).
private struct NotificationsOffSection: View {
    @Environment(ReminderScheduler.self) private var reminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if reminders.permission == .notAsked || reminders.permission == .denied {
                Section {
                    HStack {
                        Text("Notifications are off, so triggers can't run.")
                        Spacer(minLength: 12)
                        Button("Open") {
                            if reminders.permission == .notAsked {
                                Task { await reminders.requestPermission() }
                            } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("triggers.notificationsOff")
                }
            }
        }
        .task { await reminders.updatePermission() }
    }
}

/// Add trigger: a tap on a habit or a percentage adds its trigger and opens it. What already has a trigger
/// isn't listed, because there can't be two (TRG-01).
struct AddTriggerPage: View {
    private enum Kind { case habit, percentage }

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(ReminderScheduler.self) private var reminders
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @State private var kind = Kind.habit

    var body: some View {
        HabitiForm {
            Section {
                Picker("Trigger", selection: $kind) {
                    Text("Habit completed").tag(Kind.habit)
                    Text("Percentage reached").tag(Kind.percentage)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("triggers.kind")
            } footer: {
                Text(kind == .habit
                     ? "Runs when the habit becomes complete for today, at most once a day."
                     : "Runs when this share of today's habits is done, at most once a day. Part of a habit counts too: 10 of 20 pages is half a habit.")
            }
            Section {
                switch kind {
                case .habit:
                    let free = habits.filter { $0.isActive && !settings.triggers.contains(.habitCompleted($0.id)) }
                    if free.isEmpty {
                        Text("Every habit has a trigger already.").foregroundStyle(.secondary)
                    }
                    ForEach(free) { habit in
                        choice(.habitCompleted(habit.id), id: habit.name) {
                            HabitIconView(icon: habit.icon)
                            Text(habit.name)
                        }
                    }
                case .percentage:
                    ForEach(ShortcutTrigger.Event.percentages.filter { !settings.triggers.contains(.percentageReached($0)) }, id: \.self) { percentage in
                        choice(.percentageReached(percentage), id: "\(percentage)") {
                            Text(Wording.percent(Double(percentage) / 100))
                        }
                    }
                }
            }
        }
        .navigationTitle("Add trigger")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ event: ShortcutTrigger.Event, id: String, @ViewBuilder label: () -> some View) -> some View {
        let label = label()
        return Button {
            add(event)
        } label: {
            HStack(spacing: 12) {
                label
                Spacer()
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.habitiAccent)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("triggers.choose.\(id)")
    }

    private func add(_ event: ShortcutTrigger.Event) {
        guard let trigger = store.addTrigger(event) else { return }
        // The new trigger takes this page's place, so Back goes to the list.
        if !shell.settingsPath.isEmpty { shell.settingsPath.removeLast() }
        shell.settingsPath.append(SettingsPage.trigger(trigger.id))
        // TRG-08: the first trigger asks for permission, if iOS hasn't asked before.
        Task {
            await reminders.updatePermission()
            if reminders.permission == .notAsked { await reminders.requestPermission() }
        }
    }
}

/// One trigger: its switch, what it waits for, the text to look for, a test, and Delete.
struct TriggerPage: View {
    let id: UUID

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(ReminderScheduler.self) private var reminders
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @State private var copied = false
    @State private var tested = false

    var body: some View {
        HabitiForm {
            if let trigger = settings.triggers.trigger(id) {
                NotificationsOffSection()
                Section {
                    Toggle("On", isOn: Binding(get: { trigger.isOn }, set: { store.setTrigger(id, on: $0) }))
                        .accessibilityIdentifier("trigger.on")
                    Picker(trigger.habitID == nil ? "Today reaches" : "Habit", selection: Binding(
                        get: { trigger.event },
                        set: { store.changeTrigger(id, to: $0) }
                    )) {
                        ForEach(choices(for: trigger), id: \.event) { choice in
                            Text(choice.title).tag(choice.event)
                        }
                    }
                    .accessibilityIdentifier("trigger.event")
                }
                Section {
                    HStack {
                        Text(trigger.text)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("trigger.text")
                        Spacer(minLength: 12)
                        Button(copied ? "Copied" : "Copy") {
                            UIPasteboard.general.string = trigger.text
                            show($copied)
                        }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("trigger.copy")
                    }
                    NavigationLink("How to set up in Shortcuts", value: SettingsPage.triggerGuide)
                } header: {
                    Text("Text to look for")
                } footer: {
                    Text("Paste this as the title filter in your automation. It stays the same when you rename the habit. If you choose another habit or percentage here, paste the new text.")
                }
                Section {
                    Button(tested ? "Test sent" : "Send a test") {
                        reminders.send([trigger])
                        show($tested)
                    }
                    .disabled(reminders.permission != .allowed)
                    .accessibilityIdentifier("trigger.test")
                } footer: {
                    Text("Runs your automation now, if it is set up.")
                }
                Section {
                    Button("Delete trigger", role: .destructive) {
                        if !shell.settingsPath.isEmpty { shell.settingsPath.removeLast() }
                        settings.triggers.remove(id)
                    }
                    .accessibilityIdentifier("trigger.delete")
                } footer: {
                    Text("The automation stays in Shortcuts. Delete it there too if you no longer need it.")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        guard let trigger = settings.triggers.trigger(id) else { return "" }
        return trigger.percentage.map(Wording.todayReached) ?? name(trigger.habitID)
    }

    private func name(_ id: UUID?) -> String { habits.first { $0.id == id }?.name ?? "" }

    /// This trigger's own habit or percentage, and those without a trigger.
    private func choices(for trigger: ShortcutTrigger) -> [(event: ShortcutTrigger.Event, title: String)] {
        let all: [(event: ShortcutTrigger.Event, title: String)] = trigger.habitID == nil
            ? ShortcutTrigger.Event.percentages.map { (.percentageReached($0), Wording.percent(Double($0) / 100)) }
            : habits.filter { $0.isActive || $0.id == trigger.habitID }.map { (.habitCompleted($0.id), $0.name) }
        return all.filter { $0.event == trigger.event || !settings.triggers.contains($0.event) }
    }

    /// Shows that a button worked, for 2 seconds.
    private func show(_ done: Binding<Bool>) {
        done.wrappedValue = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            done.wrappedValue = false
        }
    }
}

/// How to make the automation (TRG-10). Apps can't create automations themselves.
struct TriggerGuide: View {
    var body: some View {
        ShortcutsGuide(steps: [
            "In Habiti, open the trigger and tap **Copy** beside its text.",
            "Open **Shortcuts**. Open the shortcut you want to run, or tap **+** to make one.",
            "Tap **Edit**, then **Automation**, then **Notification**.",
            "Choose **Habiti** as the app.",
            "Add a filter for **Title**, and paste the text.",
            "Check that **Automation** is on.",
            "Tap **Info**, then **Privacy**, and turn on **Allow Running When Locked**.",
            "To try it, go back to the trigger in Habiti and tap **Send a test**.",
        ], note: "You do this once for each trigger. The automation only runs on the device you set it up on.")
        .navigationTitle("Set up in Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Numbered steps to follow in Shortcuts, and a button that opens it.
struct ShortcutsGuide: View {
    let steps: [LocalizedStringKey]
    let note: LocalizedStringKey
    @Environment(\.openURL) private var openURL

    var body: some View {
        HabitiForm {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(verbatim: "\(index + 1)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Color.habitiAccent)
                        Text(step)
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text(note)
            }
            Section {
                Button("Open Shortcuts", systemImage: "arrow.up.forward.app") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
                .accessibilityIdentifier("guide.open")
            }
        }
    }
}
