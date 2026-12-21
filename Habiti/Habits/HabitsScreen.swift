import UIKit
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
    @Environment(ReminderScheduler.self) private var reminders
    @Environment(ShellState.self) private var shell
    // Remembered while the app runs, but the app always starts on Day (NAV-05, LCH-03).
    @State private var period: HabitsPeriod = .day
    /// Banners can be dismissed, and come back on the next launch if the problem is still there
    /// (design section 11.3).
    @State private var remindersBannerDismissed = false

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
                VStack(spacing: 0) {
                    if period == .day {
                        // DV-01: the date and progress sit above the picker.
                        DayHeader()
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 10)
                    }
                    Picker("View", selection: $period) {
                        ForEach(HabitsPeriod.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("habits.period")
                    if showRemindersBanner {
                        RemindersOffBanner(permission: reminders.permission) {
                            withAnimation(.snappy) { remindersBannerDismissed = true }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { bottom in
                    // NAV-04: rows that have scrolled under the top bar can't be swiped.
                    shell.swipeArbiter.rowsTop = bottom
                }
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
        .animation(.snappy, value: showRemindersBanner)
        .task { await reminders.updatePermission() }
    }

    /// PRM-01, ONB-03: the "Reminders are off" banner when iOS notifications aren't allowed.
    private var showRemindersBanner: Bool {
        !remindersBannerDismissed && (reminders.permission == .denied || reminders.permission == .notAsked)
    }
}

/// "Reminders are off. Turn on in iOS Settings." with Open and close buttons (design 11.3).
struct RemindersOffBanner: View {
    let permission: ReminderScheduler.Permission
    let close: () -> Void

    @Environment(ReminderScheduler.self) private var reminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash.fill")
                .foregroundStyle(.secondary)
            Text("Reminders are off. Turn on in iOS Settings.")
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open") {
                if permission == .notAsked {
                    Task { await reminders.requestPermission() }
                } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.glass)
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("Close"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("banner.reminders")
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
