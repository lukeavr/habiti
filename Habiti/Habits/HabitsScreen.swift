import HabitiCore
import SwiftUI
import UIKit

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
    /// Banners can be dismissed, and come back on the next launch if the problem is still there
    /// (design section 11.3).
    @State private var remindersBannerDismissed = false

    var body: some View {
        @Bindable var shell = shell
        let period = shell.period
        NavigationStack(path: $shell.habitsPath) {
            Group {
                switch period {
                case .day:
                    // After a restore the days are all new, so Day view opens on today again.
                    DayView().id(shell.restores)
                case .week, .month, .year:
                    OverviewScreen(period: period)
                }
            }
            .clearsTabBar()
            .habitiBackground(.habits)
            // The top bar: a segmented picker, which iOS draws as a glass capsule with a sliding
            // thumb. Content scrolling underneath gets the scroll edge effect (spec 2.2).
            .safeAreaBar(edge: .top) {
                VStack(spacing: 0) {
                    // NAV-08: the heading and the picker stay where they are in every view.
                    HabitsHeading()
                    Picker("View", selection: $shell.period) {
                        ForEach(HabitsPeriod.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("habits.period")
                    if let holiday = store.holiday, holiday.startDay <= store.today.number {
                        HolidayBanner(until: LocalDay(number: holiday.endDay ?? holiday.startDay))
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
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
                .habitsBar()
            }
            // White text over a dark wallpaper, for everything but the cards (BG-10).
            .textOnWallpaper()
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: HabitRoute.self) { route in
                HabitDetailScreen(habitID: route.habitID)
            }
        }
        .background(alignment: .top) {
            if shell.habitsPath.isEmpty { HabitsBarTop() }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                UndoToastView(toast: toast)
                    .padding(.bottom, RootView.barInset + 12)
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

/// "Holiday mode until 3 January" with an End button, on the Habits screen while Holiday mode is on
/// (spec 4.17).
struct HolidayBanner: View {
    let until: LocalDay
    @Environment(HabitStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "beach.umbrella.fill")
                .foregroundStyle(Color.habitiAccent)
            Text("Holiday mode until \(until.date.formatted(.dateTime.day().month(.wide)))")
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("End") {
                withAnimation(.snappy) { store.endHoliday() }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.glass)
            .accessibilityIdentifier("holiday.end")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("banner.holiday")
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
