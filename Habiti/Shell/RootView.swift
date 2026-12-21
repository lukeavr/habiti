import HabitiCore
import SwiftData
import SwiftUI

/// The three main screens, with Habits in the middle (spec 4.3), plus the + button.
enum AppTab: Hashable {
    case statistics, habits, settings
    /// The + button. It is never selected: tapping it opens the add habit sheet.
    case add

    /// The screens in order, left to right, for swiping (NAV-02).
    static let screens: [AppTab] = [.statistics, .habits, .settings]
}

/// What the add and edit sheet is showing.
enum EditorTarget: Identifiable {
    case new(HabitDraft)
    case edit(Habit)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let habit): return habit.id.uuidString
        }
    }
}

/// State shared by the shell and the screens inside it.
@MainActor
@Observable
final class ShellState {
    var selection: AppTab = .habits
    var editor: EditorTarget?
    /// Goes up by one when Habits should scroll back to now (NAV-01, DV-07).
    var scrollToNowToken = 0
    /// A day to show in Day view, set by other screens in later milestones.
    @ObservationIgnored let swipeArbiter = SwipeArbiter()
}

/// The navigation shell (spec 2.2 and 4.3).
///
/// - The standard TabView draws the Liquid Glass tab bar, with the moving glass disc.
/// - The + button is a tab with the iOS 27 prominent role, which iOS draws as a separate glass
///   circle beside the tab bar. It appears on Habits only, so on Statistics and Settings the tab bar stretches
///   across the freed space with the system's glass morph (NAV-06). Tapping it opens the add
///   sheet instead of switching screens.
/// - A horizontal swipe anywhere changes screen (FP2, NAV-02).
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Namespace private var namespace

    @State private var showOnboarding = false
    @State private var greeting: String?
    @State private var swipeOffset: CGFloat = 0
    @State private var didLaunch = false

    var body: some View {
        @Bindable var shell = shell
        TabView(selection: tabSelection) {
            Tab("Statistics", systemImage: "chart.bar.fill", value: AppTab.statistics) {
                PlaceholderScreen(
                    title: "Statistics",
                    systemImage: "chart.bar",
                    message: "Your streaks and heat maps arrive in a later build."
                )
            }
            Tab("Habits", systemImage: "checkmark.circle.fill", value: AppTab.habits) {
                HabitsScreen()
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                SettingsPlaceholderScreen()
            }
            if shell.selection == .habits {
                Tab("Add habit", systemImage: "plus", value: AppTab.add, role: .prominent) {
                    Color.clear
                }
            }
        }
        .tabBarMinimizeBehavior(.never)
        .offset(x: swipeOffset)
        .gesture(screenSwipe)
        .sensoryFeedback(.selection, trigger: shell.selection)
        .overlay(alignment: .bottomTrailing) {
            // Where the + button sits, so the add sheet can expand out of it (spec 2.2).
            Color.clear
                .frame(width: 56, height: 56)
                .matchedTransitionSource(id: "add", in: namespace)
                .padding(.trailing, 20)
                .padding(.bottom, 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(item: $shell.editor) { target in
            HabitEditorSheet(target: target, today: store.today)
                .navigationTransition(.zoom(sourceID: "add", in: namespace))
        }
        .overlay(alignment: .top) {
            if let greeting {
                GreetingCapsule(text: greeting)
                    .padding(.top, 60)
                    .transition(.opacity)
                    .onTapGesture { dismissGreeting() }
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                showOnboarding = false
            }
        }
        .onAppear(perform: launch)
    }

    /// Tapping + opens the add sheet; tapping the current tab scrolls it back to its start (NAV-01).
    private var tabSelection: Binding<AppTab> {
        Binding {
            shell.selection
        } set: { newValue in
            if newValue == .add {
                shell.editor = .new(HabitDraft(today: store.today))
            } else if newValue == shell.selection {
                if newValue == .habits { shell.scrollToNowToken += 1 }
            } else {
                shell.selection = newValue
            }
        }
    }

    /// Swipes between the three screens, with no wrap-around (NAV-02). A swipe must travel at least
    /// 25% of the screen width, or be a quick flick.
    private var screenSwipe: HorizontalPan {
        HorizontalPan(
            onChanged: { value in
                guard !shell.swipeArbiter.rowRecentlySwiped else {
                    swipeOffset = 0
                    return
                }
                let index = AppTab.screens.firstIndex(of: shell.selection) ?? 1
                let atEdge = (value.translation > 0 && index == 0) || (value.translation < 0 && index == AppTab.screens.count - 1)
                // A slight rubber band at the ends, and a gentle follow elsewhere.
                swipeOffset = value.translation * (atEdge ? 0.08 : 0.15)
            },
            onEnded: { value in
                defer {
                    withAnimation(.spring(duration: 0.3)) { swipeOffset = 0 }
                }
                guard !shell.swipeArbiter.rowRecentlySwiped, shell.editor == nil else { return }
                let travelled = abs(value.translation) > value.width * 0.25
                let flicked = abs(value.velocity) > 700
                guard travelled || flicked else { return }
                let index = AppTab.screens.firstIndex(of: shell.selection) ?? 1
                // Swiping right (finger moving right) shows the screen on the left.
                let target = value.translation > 0 ? index - 1 : index + 1
                guard AppTab.screens.indices.contains(target) else { return }
                withAnimation(.snappy) {
                    shell.selection = AppTab.screens[target]
                }
            },
            onCancelled: {
                withAnimation(.spring(duration: 0.3)) { swipeOffset = 0 }
            }
        )
    }

    private func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        // Onboarding shows once, on the first launch on a device with no habits (ONB-01).
        if !settings.onboardingDone && habits.isEmpty {
            showOnboarding = true
            return
        }
        settings.onboardingDone = true
        // The greeting fades in over the Habits screen for under a second, only on a fresh launch
        // (LCH-01, LCH-02). It never delays using the app.
        withAnimation(.easeOut(duration: 0.2)) {
            greeting = settings.greeting
        }
        Task {
            try? await Task.sleep(for: .milliseconds(850))
            dismissGreeting()
        }
    }

    private func dismissGreeting() {
        withAnimation(.easeIn(duration: 0.15)) {
            greeting = nil
        }
    }
}

/// The launch greeting: a glass capsule (LCH-01).
struct GreetingCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.headline)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .accessibilityIdentifier("greeting")
    }
}

/// A simple empty screen used until each tab is built.
struct PlaceholderScreen: View {
    let title: LocalizedStringKey
    let systemImage: String
    let message: LocalizedStringKey

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
                .navigationTitle(title)
        }
    }
}

/// Settings arrives in M3. Until then it shows which build is installed.
struct SettingsPlaceholderScreen: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ContentUnavailableView(
                        "Settings arrive in a later build",
                        systemImage: "gearshape",
                        description: Text("Profile, reminders, appearance and more come in M3.")
                    )
                }
                Section("About") {
                    LabeledContent("Version", value: BuildInfo.version)
                    LabeledContent("Build", value: BuildInfo.flavour)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

enum BuildInfo {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var flavour: String {
        #if SIDELOAD
        return String(localized: "Sideload (data stays on this iPhone)")
        #else
        return String(localized: "Standard")
        #endif
    }
}
