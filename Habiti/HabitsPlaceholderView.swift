import HabitiCore
import SwiftUI

/// The placeholder Habits screen for M0 (acceptance criterion M0-04). Day view replaces it in M1.
struct HabitsPlaceholderView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text(Self.todayTitle)
                    .font(.title2.weight(.semibold))
                    .accessibilityIdentifier("habits.today")

                ContentUnavailableView(
                    "No habits yet",
                    systemImage: "checkmark.circle",
                    description: Text("Habits you add will appear here.")
                )

                Text(Self.buildLabel)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("habits.build")
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Habits")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Today's date, such as "Monday 21 December", worked out by HabitiCore's day rules (DAY-01).
    static var todayTitle: String {
        let clock = DayClock(timeZone: .current)
        let today = clock.habitDay(containing: .now)
        let midday = clock.instant(of: WallClockTime(hour: 12, minute: 0)!, on: today)
        return midday.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// Shows which kind of build is installed, so a sideloaded build is easy to recognise.
    static var buildLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        #if SIDELOAD
        let flavour = "Sideload build (data stays on this iPhone)"
        #else
        let flavour = "Build"
        #endif
        return "\(flavour) · \(version) (\(build))"
    }
}

#Preview {
    HabitsPlaceholderView()
}
