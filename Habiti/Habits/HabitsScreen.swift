import SwiftUI

/// The Day, Week, Month and Year views of the Habits screen (G5).
enum HabitsPeriod: String, CaseIterable, Identifiable {
    case day, week, month, year
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        }
    }
}

/// The Habits screen: the top bar, the selected view, and the undo toast.
struct HabitsScreen: View {
    @Environment(HabitStore.self) private var store
    // Remembered while the app runs, but the app always starts on Day (NAV-05, LCH-03).
    @State private var period: HabitsPeriod = .day

    var body: some View {
        NavigationStack {
            Group {
                switch period {
                case .day:
                    DayView()
                case .week, .month, .year:
                    ContentUnavailableView(
                        "Coming in a later build",
                        systemImage: "square.grid.3x3.fill",
                        description: Text("Week, Month and Year views arrive in M3.")
                    )
                }
            }
            // The top bar: a segmented picker, which iOS draws as a glass capsule with a sliding
            // thumb. Content scrolling underneath gets the scroll edge effect (spec 2.2).
            .safeAreaBar(edge: .top) {
                Picker("View", selection: $period) {
                    ForEach(HabitsPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityIdentifier("habits.period")
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                UndoToastView(toast: toast)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .animation(.snappy, value: store.toast)
        // Plain system haptics in M1. Sounds and the full feedback styles arrive in M2.
        .sensoryFeedback(.success, trigger: store.completionCount)
        .sensoryFeedback(.impact(weight: .light), trigger: store.undoCount)
    }
}

/// A glass capsule such as "Vitamins done · Undo", shown for 4 seconds (DV-08).
struct UndoToastView: View {
    @Environment(HabitStore.self) private var store
    let toast: UndoToast

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            if toast.action != .none {
                Button("Undo") {
                    withAnimation(.snappy) { store.undo(toast) }
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("toast.undo")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("toast")
        .task(id: toast.id) {
            try? await Task.sleep(for: .seconds(4))
            if store.toast == toast {
                withAnimation(.snappy) { store.toast = nil }
            }
        }
    }
}
