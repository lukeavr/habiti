import SwiftUI

/// The three main screens, with Habits in the middle (spec 4.3).
enum AppTab: Hashable {
    case statistics, habits, settings
}

/// The navigation shell. The standard TabView gets the Liquid Glass tab bar from the system
/// (spec 2.2). The + button, swipes between screens and the glass morph arrive in M1.
struct RootView: View {
    // The app always opens on Habits (LCH-03).
    @State private var selection: AppTab = .habits

    var body: some View {
        TabView(selection: $selection) {
            Tab("Statistics", systemImage: "chart.bar.fill", value: AppTab.statistics) {
                PlaceholderScreen(
                    title: "Statistics",
                    systemImage: "chart.bar",
                    message: "Your streaks and heat maps will appear here."
                )
            }
            Tab("Habits", systemImage: "checkmark.circle.fill", value: AppTab.habits) {
                HabitsPlaceholderView()
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                PlaceholderScreen(
                    title: "Settings",
                    systemImage: "gearshape",
                    message: "Settings arrive in a later build."
                )
            }
        }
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

#Preview {
    RootView()
}
