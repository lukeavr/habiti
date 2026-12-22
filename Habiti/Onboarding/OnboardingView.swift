import HabitiCore
import SwiftUI

/// Onboarding (spec 4.2): Welcome, Name, Reminders and First habit.
struct OnboardingView: View {
    let finish: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ReminderScheduler.self) private var reminders

    enum Step: Int, CaseIterable {
        case welcome, name, reminders, firstHabit
    }

    @State private var step = Step.welcome
    @State private var name = ""
    @State private var editor: EditorTarget?
    @State private var choosingBackup = false
    /// After a restore only the reminders step is left (BAK-04, BR6).
    @State private var restored = false
    @FocusState private var nameFocused: Bool

    private static let maximumNameLength = 30

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch step {
                case .welcome: welcome
                case .name: nameStep
                case .reminders: remindersStep
                case .firstHabit: firstHabit
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.snappy, value: step)
            .toolbar {
                // ONB-01: a back button and a step counter on every step after the first.
                if step != .welcome && !restored {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward") {
                            step = Step(rawValue: step.rawValue - 1) ?? .welcome
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .sheet(item: $editor) { target in
            HabitEditorSheet(target: target, today: store.today) {
                // Let the sheet finish closing before onboarding closes too.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    complete()
                }
            }
        }
        .restoresBackup(isChoosing: $choosingBackup) {
            restored = true
            step = .reminders
        }
        .interactiveDismissDisabled()
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 88))
                .foregroundStyle(Color.habitiAccent)
                .symbolEffect(.bounce, value: step)
            Text("Welcome to Habiti")
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Build habits with a satisfying tap, and watch your streaks grow.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button {
                step = .name
            } label: {
                Text("Get started").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.start")
            Button {
                choosingBackup = true
            } label: {
                Text("Restore from a backup").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.restore")
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("What should we call you?")
                .font(.largeTitle.weight(.bold))
            Text("Optional. It's only used in the greeting when you open Habiti.")
                .foregroundStyle(.secondary)
            TextField("Your name", text: $name)
                .font(.title3)
                .textContentType(.givenName)
                .submitLabel(.continue)
                .focused($nameFocused)
                .padding(14)
                .background(Color.habitiCard, in: .rect(cornerRadius: 14))
                .onChange(of: name) { _, value in
                    if value.count > Self.maximumNameLength {
                        name = String(value.prefix(Self.maximumNameLength))
                    }
                }
                .onSubmit(saveName)
                .accessibilityIdentifier("onboarding.name")
            // ONB-02: the preview shows the words and style of the welcome (LCH-01).
            HStack {
                Spacer()
                WelcomeArt(greeting: greetingPreview, size: 84)
                Spacer()
            }
            .padding(.top, 8)
            Spacer()
            HStack {
                Button("Skip") {
                    name = ""
                    saveName()
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                Spacer()
                Button("Continue", action: saveName)
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("onboarding.continue")
            }
        }
        .onAppear { nameFocused = true }
    }

    private var greetingPreview: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Welcome back.") : String(localized: "Welcome back, \(trimmed).")
    }

    /// ONB-03: explains reminders with an example notification before iOS shows its own prompt.
    private var remindersStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Gentle reminders")
                .font(.largeTitle.weight(.bold))
            Text("Habiti reminds you at each habit's time. Mark it done right from the notification, or snooze it.")
                .foregroundStyle(.secondary)
            // An example notification.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.habitiAccent)
                        .frame(width: 30, height: 30)
                        .overlay(Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Habiti").font(.subheadline.weight(.semibold))
                        Text("Time to Meditate.").font(.subheadline)
                    }
                }
                HStack(spacing: 8) {
                    Text("Done").frame(maxWidth: .infinity)
                    Text("Snooze").frame(maxWidth: .infinity)
                }
                .font(.subheadline.weight(.medium))
                .padding(.vertical, 8)
                .background(Color(.tertiarySystemFill), in: .capsule)
            }
            .padding(14)
            .background(Color.habitiCard, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Example notification: Time to Meditate, with Done and Snooze buttons."))
            Text("Example notification")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            Spacer()
            Button {
                Task {
                    await reminders.requestPermission()
                    remindersDone()
                }
            } label: {
                Text("Turn on reminders").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.remindersOn")
            Button {
                // The Habits screen then shows the "Reminders are off" banner.
                remindersDone()
            } label: {
                Text("Not now").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.remindersLater")
        }
    }

    private var firstHabit: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Pick a first habit")
                .font(.largeTitle.weight(.bold))
            Text("You can change everything about it later.")
                .foregroundStyle(.secondary)
            // ONB-04: six suggestions, each opening the add sheet pre-filled.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(HabitSuggestion.allCases) { suggestion in
                    Button {
                        editor = .new(suggestion.draft(today: store.today))
                    } label: {
                        VStack(spacing: 8) {
                            HabitIconView(icon: suggestion.icon, size: 26)
                            Text(suggestion.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96)
                        .background(Color.habitiCard, in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboarding.suggestion.\(suggestion.rawValue)")
                }
            }
            Button {
                editor = .new(HabitDraft(today: store.today))
            } label: {
                Text("Create my own").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            Spacer()
            HStack {
                Spacer()
                Button("Skip") { complete() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
        }
    }

    private func saveName() {
        settings.userName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        nameFocused = false
        step = .reminders
    }

    private func remindersDone() {
        if restored { complete() } else { step = .firstHabit }
    }

    private func complete() {
        settings.onboardingDone = true
        finish()
    }
}
