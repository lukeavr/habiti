#if DEBUG
import HabitiCore
import SwiftUI
import WidgetKit

/// Every widget at every size, drawn in the app from its real content. For the screen tests only, which
/// photograph it (M4-34): the Home Screen itself can't be tested as exactly.
struct WidgetGallery: View {
    let writer: WidgetWriter
    @Environment(Appearance.self) private var appearance
    @State private var snapshot: WidgetSnapshot?
    @State private var page = 0

    var body: some View {
        VStack(spacing: 12) {
            Picker("Widgets", selection: $page) {
                Text(verbatim: "Small").tag(0)
                Text(verbatim: "Large").tag(1)
                Text(verbatim: "Extra large").tag(2)
                Text(verbatim: "Empty").tag(3)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("gallery.page")
            if let snapshot { widgets(snapshot) }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color(.systemGroupedBackground))
        // Again when the colour has been matched to the wallpaper.
        .task(id: appearance.accentUIColor) { snapshot = await writer.snapshot() }
    }

    @ViewBuilder
    private func widgets(_ snapshot: WidgetSnapshot) -> some View {
        let now = Date.now
        let habit = snapshot.streaks.dropFirst().first ?? snapshot.streaks.first
        switch page {
        case 0:
            HStack(spacing: 12) {
                frame(158, 158) { TodayWidgetView(snapshot: snapshot, date: now, family: .systemSmall) }
                frame(158, 158) { StreakWidgetView(streak: habit, snapshot: snapshot, family: .systemSmall) }
            }
            frame(338, 158) { TodayWidgetView(snapshot: snapshot, date: now, family: .systemMedium) }
            frame(338, 158) { WeekWidgetView(snapshot: snapshot, date: now) }
            HStack(spacing: 12) {
                StreakWidgetView(streak: habit, snapshot: snapshot, family: .accessoryCircular).frame(width: 72, height: 72)
                StreakWidgetView(streak: snapshot.streaks.first, snapshot: snapshot, family: .accessoryRectangular).frame(width: 172, height: 72)
            }
        case 1:
            frame(338, 354) { MonthWidgetView(snapshot: snapshot, date: now) }
            frame(338, 354) { YearWidgetView(snapshot: snapshot, date: now, family: .systemLarge) }
        case 2:
            frame(338, 560) { YearWidgetView(snapshot: snapshot, date: now, family: .systemExtraLargePortrait) }
        default:
            frame(158, 158) { WidgetEmpty() }
        }
    }

    private func frame(_ width: CGFloat, _ height: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(16)
            .frame(width: width, height: height)
            .background(Color(.systemBackground), in: .rect(cornerRadius: 24))
    }
}
#endif
