import HabitiCore
import SwiftUI
import UniformTypeIdentifiers

/// Restore from backup (BAK-04): the Files picker, a preview of what is in the file, and the questions
/// before anything is replaced. Used by Settings › Data and the Welcome step of onboarding.
struct RestoreFlow: ViewModifier {
    /// Opens the Files picker when it becomes true.
    @Binding var isChoosing: Bool
    /// Runs after a restore, once the preview has closed.
    var finished: () -> Void = {}

    @State private var picking = false
    @State private var opened: OpenedBackup?
    @State private var problem: String?
    @State private var restored = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isChoosing) { _, choosing in
                guard choosing else { return }
                isChoosing = false
                #if DEBUG
                // UI tests can't use the Files picker, so they open a made-up backup.
                if ProcessInfo.processInfo.arguments.contains("-sampleBackup") {
                    if let data = try? SampleBackup.make().data() { read(data) }
                    return
                }
                #endif
                picking = true
            }
            // Any file can be picked, because one sent from a PC may lose its type. The wrong ones are
            // refused with a message (BAK-05).
            .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { open(url) }
            }
            .sheet(item: $opened, onDismiss: { if restored { finished() } }) { opened in
                RestorePreview(backup: opened.backup) { restored = true }
                    .environment(\.isOverWallpaper, false)
            }
            .alert("Restore from backup", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
    }

    private struct OpenedBackup: Identifiable {
        let id = UUID()
        let backup: Backup
    }

    private func open(_ url: URL) {
        Task {
            let data = await Task.detached(priority: .userInitiated) { () -> Data? in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                // The coordinator downloads the file first when it is still in iCloud Drive.
                var data: Data?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { data = try? Data(contentsOf: $0) }
                return data
            }.value
            if let data { read(data) } else { problem = String(localized: "The file couldn't be read.") }
        }
    }

    private func read(_ data: Data) {
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Backup, Backup.ReadError> in
                do throws(Backup.ReadError) { return .success(try Backup.read(data)) } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let backup):
                restored = false
                opened = OpenedBackup(backup: backup)
            case .failure(.notABackup):
                problem = String(localized: "This file isn't a Habiti backup. Nothing has changed.")
            case .failure(.damaged):
                problem = String(localized: "This backup is damaged and can't be restored. Nothing has changed.")
            case .failure(.newerVersion):
                problem = String(localized: "This backup was made by a newer version of Habiti. Update Habiti, then try again. Nothing has changed.")
            }
        }
    }
}

extension View {
    func restoresBackup(isChoosing: Binding<Bool>, finished: @escaping () -> Void = {}) -> some View {
        modifier(RestoreFlow(isChoosing: isChoosing, finished: finished))
    }
}

/// What a backup holds. Nothing changes until the user confirms (BAK-04).
private struct RestorePreview: View {
    let backup: Backup
    let onRestored: () -> Void

    @Environment(HabitStore.self) private var store
    @Environment(Appearance.self) private var appearance
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case preview, restoring, done }
    @State private var phase = Phase.preview
    @State private var askReplace = false
    @State private var confirmReplace = false
    @State private var saved: SharedFile?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            HabitiForm {
                if phase == .done {
                    Section {
                        Label("Your habits are back.", systemImage: "checkmark.circle.fill")
                            .accessibilityIdentifier("restore.finished")
                    }
                } else {
                    contents
                }
            }
            .navigationTitle("Restore from backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if phase == .preview {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) { dismiss() }
                            .accessibilityIdentifier("restore.cancel")
                    }
                }
                if phase == .done {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("restore.done")
                    }
                }
            }
        }
        .interactiveDismissDisabled(phase == .restoring)
        .sheet(item: $saved) { ShareSheet(url: $0.url) }
        .alert("Replace everything in Habiti?", isPresented: $askReplace) {
            Button("Back up first") { backUp() }
            Button("Replace", role: .destructive) {
                // The second alert can only open once the first has closed.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    confirmReplace = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The habits, history and settings in Habiti now will be deleted, and those in the backup take their place.")
        }
        .alert("Are you sure?", isPresented: $confirmReplace) {
            Button("Replace everything", role: .destructive) { restore() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert("Restore from backup", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    @ViewBuilder
    private var contents: some View {
        Section {
            LabeledContent("Made on", value: backup.createdAt.formatted(date: .long, time: .shortened))
            LabeledContent("Habits", value: backup.habits.count.formatted())
            LabeledContent("Log entries", value: backup.logCount.formatted())
                .accessibilityIdentifier("restore.logs")
            if let days = backup.loggedDays {
                LabeledContent("First day logged", value: days.lowerBound.date.formatted(date: .long, time: .omitted))
                LabeledContent("Last day logged", value: days.upperBound.date.formatted(date: .long, time: .omitted))
            }
        } header: {
            Text("In this backup")
        } footer: {
            Text("Your settings are restored as well. The wallpaper isn't in the backup, so it stays as it is on this device.")
        }
        Section {
            Button {
                if store.allHabits().isEmpty { restore() } else { askReplace = true }
            } label: {
                HStack {
                    Text("Restore")
                    if phase == .restoring {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(phase == .restoring)
            .accessibilityIdentifier("restore.start")
        }
    }

    private func backUp() {
        Task {
            do {
                saved = SharedFile(url: try await store.writeBackup(appearance: appearance))
            } catch {
                failure = String(localized: "The backup couldn't be made. Check that your device has free space.")
            }
        }
    }

    private func restore() {
        phase = .restoring
        // Close open pages first, so none of them shows a habit that is about to go.
        shell.closeHabitPages()
        Task {
            // Lets the progress wheel appear before the work starts.
            try? await Task.sleep(for: .milliseconds(100))
            do {
                try store.restore(backup, appearance: appearance)
                shell.restores += 1
                onRestored()
                phase = .done
            } catch {
                phase = .preview
                failure = String(localized: "The backup couldn't be restored. Your data is as it was.")
            }
        }
    }
}

/// A file for the share sheet.
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

#if DEBUG
/// A made-up backup for UI tests: Teeth, with a tap that adds 1 minute and ten days of history.
enum SampleBackup {
    @MainActor static func make() -> Backup {
        let today = LocalDay(date: .now)
        let start = today.adding(days: -10)
        let logs = (1...10).map { back in
            Backup.Log(
                id: UUID(), day: today.adding(days: -back).number, kind: LogKind.amount.rawValue, amount: 2,
                loggedAt: today.adding(days: -back).date, source: "app", actionID: UUID()
            )
        }
        let teeth = Backup.Habit(
            id: UUID(), name: "Teeth", icon: "sf:mouth.fill", sortOrder: 0, createdAt: start.date, startDay: start.number, endKind: "never",
            reminderOn: false, tap: TapBehaviour.addAmount.rawValue, tapAmount: 1,
            versions: [Backup.Version(
                from: start.number, rule: "FREQ=DAILY", times: "", tracking: "measured", unitSingular: "minute", unitPlural: "minutes",
                target: 2, step: 1, partialMinimum: 0.5, dayBoundaryMinutes: 0
            )],
            logs: logs
        )
        var settings = Backup.Settings()
        settings.userName = "Alex"
        return Backup(createdAt: .now, app: BuildInfo.version, habits: [teeth], holidays: [], imports: [], settings: settings)
    }
}
#endif
