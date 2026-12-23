import HabitiCore
import SwiftUI

/// The hidden feedback lab (FP6, spec 12.5): plays every feedback moment in every style, so the
/// haptics can be tuned on a real iPhone without making habits, and loads test data for the speed
/// and scrolling checks. Open it by tapping the build number in Settings › About seven times.
struct FeedbackLab: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @State private var loading = false
    @State private var message: String?
    @State private var confirmDelete = false

    var body: some View {
        HabitiForm {
            ForEach(SoundStyle.allCases) { style in
                Section(style.title) {
                    ForEach(FeedbackMoment.allCases, id: \.self) { moment in
                        Button {
                            FeedbackPlayer.shared.playMoment(moment, style: style, haptics: settings.hapticsOn, sounds: settings.soundsOn)
                        } label: {
                            Label(title(moment), systemImage: "play.circle")
                        }
                    }
                }
            }

            Section {
                Toggle("Count the frames of a swipe", isOn: Bindable(shell.motion.meter).isOn)
                    .accessibilityIdentifier("lab.swipeMeter")
                LabeledContent("Corner radius", value: Double(shell.motion.cornerRadius), format: .number.precision(.fractionLength(0...1)))
                    .accessibilityIdentifier("lab.cornerRadius")
            } header: {
                Text("Swiping")
            } footer: {
                Text("Shows at the top of the screen how many frames the last swipe between screens had, how many were missed, and how long the first one took after you lifted your finger. It goes off when Habiti closes.")
            }

            Section {
                Button("Show the milestone celebration", systemImage: "flag.checkered") {
                    store.celebrations.append(Celebration(habitName: String(localized: "Meditate"), value: 30, unit: .days, isBest: true, whileAway: false))
                    FeedbackPlayer.shared.play(.moment(.milestone), settings: settings)
                }
                Button("Show the perfect day celebration", systemImage: "star") {
                    store.celebrations.append(.perfectDay(habits: 6))
                }
                Button("Add a habit one day from a 7-day streak", systemImage: "plus.circle") {
                    store.loadMilestoneTestHabit()
                    message = String(localized: "Added \"Milestone test\". Complete it today to reach 7 days.")
                }
            } header: {
                Text("Celebrations")
            } footer: {
                Text("For checking M2-10: completing the test habit today reaches a 7-day perfect streak.")
            }

            Section {
                Button {
                    Task { await loadTestData() }
                } label: {
                    HStack {
                        Label("Load test data", systemImage: "tray.and.arrow.down")
                        Spacer()
                        if loading { ProgressView() }
                    }
                }
                .disabled(loading)
                Button("Delete all habits", systemImage: "trash", role: .destructive) {
                    confirmDelete = true
                }
                .confirmationDialog("Delete every habit and its history?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete all habits", role: .destructive) {
                        store.deleteAllHabits()
                        message = String(localized: "Every habit was deleted.")
                    }
                    Button("Cancel", role: .cancel) {}
                }
            } header: {
                Text("Test data")
            } footer: {
                Text(message ?? String(localized: "Creates 50 habits with 5 years of history, for checking speed and scrolling. It takes a little while."))
            }
        }
        .navigationTitle("Feedback lab")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(_ moment: FeedbackMoment) -> String {
        switch moment {
        case .milestone: return String(localized: "Streak milestone")
        case .perfectDay: return String(localized: "Perfect day")
        case .early: return String(localized: "Early completion")
        case .normal: return String(localized: "Normal completion")
        case .partial: return String(localized: "Partial log")
        }
    }

    private func loadTestData() async {
        loading = true
        message = String(localized: "Loading…")
        let count = await HabitStore.loadTestData(container: AppEnvironment.shared.container, today: store.today, deviceID: settings.deviceID)
        store.invalidate()
        // Milestones in the generated history aren't celebrated.
        store.checkMilestones(silently: true)
        store.onChange()
        loading = false
        message = String(localized: "Added 50 habits and \(count) logs.")
    }
}
