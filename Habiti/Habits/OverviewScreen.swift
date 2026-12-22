import HabitiCore
import SwiftUI

/// A month of a year, for the calendars in Month view, Year view and Habit detail.
struct CalendarMonth: Hashable, Identifiable {
    let year: Int
    let month: Int

    init(_ day: LocalDay) {
        year = day.year
        month = day.month
    }

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    var id: Int { year * 12 + month - 1 }
    var first: LocalDay { LocalDay(year: year, month: month, day: 1)! }
    var last: LocalDay { first.adding(days: LocalDay.daysIn(month: month, year: year) - 1) }

    /// The empty cells before the 1st, with weeks starting on the user's first day (DAY-05).
    var leadingBlanks: Int {
        WeekStart.fixed(HabitCalendar.weekStart).startOfWeek(containing: first).days(until: first)
    }

    var weekCount: Int { (leadingBlanks + LocalDay.daysIn(month: month, year: year) + 6) / 7 }

    /// "December 2026".
    var title: String { first.date.formatted(.dateTime.month(.wide).year()) }
    /// "Dec".
    var shortTitle: String { first.date.formatted(.dateTime.month(.abbreviated)) }

    /// Every month from the one holding `first` to the one holding `last`.
    static func months(from first: LocalDay, through last: LocalDay) -> [CalendarMonth] {
        let start = CalendarMonth(first).id, end = max(CalendarMonth(last).id, start)
        return (start...end).map { CalendarMonth(year: $0 / 12, month: $0 % 12 + 1) }
    }
}

/// The four shading steps of the accent colour (spec 2.4, PRF-03). Every heat map uses these, so a day
/// looks the same everywhere (M3-01).
enum HeatMapColour {
    @MainActor static func fill(_ shading: DayScore.Shading) -> Color {
        switch shading {
        case .none: return Color.habitiAccent.opacity(0.12)
        case .some: return Color.habitiAccent.opacity(0.35)
        case .most: return Color.habitiAccent.opacity(0.65)
        case .all: return Color.habitiAccent
        }
    }

    /// A past day with nothing due has a faint grey cell.
    @MainActor static func fill(_ overview: DayOverview) -> Color {
        overview.dueCount == 0 ? Color(.quaternarySystemFill) : fill(overview.shading)
    }

    @MainActor static func fill(_ cell: HabitDayCell) -> Color {
        switch cell {
        case .notDue: return Color(.quaternarySystemFill)
        case .failed, .open: return fill(DayScore.Shading.none)
        case .partial: return fill(.most)
        case .complete: return fill(.all)
        }
    }
}

/// The Week, Month and Year views: stacked periods with the newest at the bottom (spec 4.5 to 4.7).
struct OverviewScreen: View {
    let period: HabitsPeriod

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell

    private static let endID = "end"

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = settings.clock.habitDay(containing: context.date)
            let first = min(Overviews.firstDay(of: store.trackedHabits()) ?? today, today)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: period == .week ? 28 : 32) {
                        switch period {
                        case .week:
                            ForEach(weeks(from: first, through: today), id: \.self) { start in
                                WeekBars(start: start, today: today)
                            }
                        case .month:
                            ForEach(CalendarMonth.months(from: first, through: today)) { month in
                                MonthHeatMap(month: month, today: today)
                            }
                        default:
                            // YR-03: a year before the first habit isn't shown.
                            ForEach(first.year...today.year, id: \.self) { year in
                                YearHeatMap(year: year, today: today)
                            }
                        }
                        Color.clear.frame(height: 1).id(Self.endID)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                .defaultScrollAnchor(.top, for: .alignment)
                .onChange(of: shell.scrollToNowToken) {
                    withAnimation(.snappy) { proxy.scrollTo(Self.endID, anchor: .bottom) }
                }
            }
            // A new scroll position for each view.
            .id(period)
        }
    }

    private func weeks(from first: LocalDay, through today: LocalDay) -> [LocalDay] {
        let week = WeekStart.fixed(HabitCalendar.weekStart)
        let start = week.startOfWeek(containing: first)
        let count = start.days(until: week.startOfWeek(containing: today)) / 7
        return (0...max(count, 0)).map { start.adding(days: $0 * 7) }
    }
}

/// The glass callout of a long press: "Tuesday, 3 of 4 habits done" (WK-02).
private struct DayCallout: ViewModifier {
    let overview: DayOverview
    let today: LocalDay
    @State private var shown = false
    @Environment(ShellState.self) private var shell

    func body(content: Content) -> some View {
        if overview.day > today {
            content.accessibilityHidden(true)
        } else {
            content
                .contentShape(.rect)
                // One gesture for both, so lifting the finger after a long press isn't a tap as well.
                .gesture(
                    LongPressGesture(minimumDuration: 0.35).exclusively(before: TapGesture()).onEnded { value in
                        switch value {
                        case .first: shown = true
                        case .second: shell.openDay(overview.day)
                        }
                    }
                )
                .popover(isPresented: $shown) {
                    Text(Wording.dayCallout(overview))
                        .font(.subheadline.weight(.medium))
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .presentationCompactAdaptation(.popover)
                        .accessibilityIdentifier("day.callout")
                }
                .sensoryFeedback(.selection, trigger: shown) { _, new in new }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(Wording.dayCallout(overview)))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { shell.openDay(overview.day) }
                .accessibilityIdentifier("overview.\(overview.day)")
        }
    }
}

/// One week: seven bars filled to the day score, with the dates below (WK-01, WK-03).
private struct WeekBars: View {
    let start: LocalDay
    let today: LocalDay
    @Environment(HabitStore.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { index in
                    let day = start.adding(days: index)
                    let overview = store.overview(of: day, today: today)
                    VStack(spacing: 8) {
                        bar(overview)
                        Text(Wording.weekdayLetter(day.weekday))
                            .font(.footnote.weight(day == today ? .bold : .medium))
                            .foregroundStyle(day == today ? Color.primary : Color.habitiSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(DayCallout(overview: overview, today: today))
                }
            }
            Text(Wording.dayRange(start...start.adding(days: 6)))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.habitiSecondary)
        }
    }

    private func bar(_ overview: DayOverview) -> some View {
        let future = overview.day > today
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(HeatMapColour.fill(overview.shading))
                    .frame(height: geometry.size.height * (overview.score ?? 0))
            }
        }
        .frame(height: 260)
        .background(future ? Color.clear : Color.habitiAccent.opacity(overview.dueCount == 0 ? 0.04 : 0.1))
        .clipShape(shape)
        .overlay {
            if overview.day == today {
                shape.strokeBorder(Color.habitiAccent, lineWidth: 2)
            } else {
                shape.strokeBorder(Color(.separator), lineWidth: 1)
            }
        }
        .animation(.snappy, value: overview.score)
    }
}

/// A calendar grid of one month. `cell` draws each day.
struct MonthGrid<Cell: View>: View {
    let month: CalendarMonth
    var spacing: CGFloat = 6
    @ViewBuilder let cell: (LocalDay) -> Cell

    var body: some View {
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(0..<month.weekCount, id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let day = month.first.adding(days: week * 7 + column - month.leadingBlanks)
                        if day >= month.first && day <= month.last {
                            cell(day)
                        } else {
                            Color.clear
                                .gridCellUnsizedAxes(.vertical)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }
}

/// The letters above a month's columns.
struct WeekdayLetters: View {
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Wording.orderedWeekdays, id: \.self) { weekday in
                Text(Wording.weekdayLetter(weekday))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.habitiSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One month as a heat map with day numbers (MN-01 to MN-03).
private struct MonthHeatMap: View {
    let month: CalendarMonth
    let today: LocalDay
    @Environment(HabitStore.self) private var store

    var body: some View {
        let days = month.first...min(month.last, max(today, month.first))
        let nothingDue = (0...days.lowerBound.days(until: days.upperBound))
            .allSatisfy { store.overview(of: days.lowerBound.adding(days: $0), today: today).dueCount == 0 }
        VStack(alignment: .leading, spacing: 10) {
            Text(month.title)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            WeekdayLetters()
            MonthGrid(month: month) { day in
                cell(store.overview(of: day, today: today))
            }
            if nothingDue {
                Text("No habits were due in this period.")
                    .font(.footnote)
                    .foregroundStyle(Color.habitiSecondary)
            }
        }
    }

    private func cell(_ overview: DayOverview) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(overview.day > today ? Color.clear : HeatMapColour.fill(overview))
            .frame(height: 48)
            .overlay {
                Text(verbatim: "\(overview.day.day)")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(numberColour(overview))
            }
            .overlay {
                if overview.day == today { shape.strokeBorder(Color.primary, lineWidth: 2) }
            }
            .modifier(DayCallout(overview: overview, today: today))
    }

    private func numberColour(_ overview: DayOverview) -> Color {
        if overview.day > today { return .secondary }
        return overview.dueCount > 0 && overview.shading == .all ? .white : .primary
    }
}

/// Twelve small months, shaded by day score (YR-01, YR-02).
private struct YearHeatMap: View {
    let year: Int
    let today: LocalDay
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // YR-02: two columns with larger text sizes.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "\(year)")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(1...12, id: \.self) { month in
                    miniMonth(CalendarMonth(year: year, month: month))
                }
            }
        }
    }

    private func miniMonth(_ month: CalendarMonth) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(month.shortTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.habitiSecondary)
            // A single drawing for each month: 365 separate views would make scrolling slow.
            MiniMonth(month: month, today: today, colours: colours(month)) { day in
                shell.openDay(day)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText(month)))
        .accessibilityIdentifier("year.\(month.year)-\(month.month)")
    }

    private func overviews(_ month: CalendarMonth) -> [DayOverview] {
        guard month.first <= today else { return [] }
        return (0...month.first.days(until: min(month.last, today))).map {
            store.overview(of: month.first.adding(days: $0), today: today)
        }
    }

    private func colours(_ month: CalendarMonth) -> [Color] {
        overviews(month).map { HeatMapColour.fill($0) }
    }

    private func accessibilityText(_ month: CalendarMonth) -> String {
        let perfect = overviews(month).filter(\.isPerfect).count
        return month.title + ", " + String(localized: "\(perfect) perfect days")
    }
}

private struct MiniMonth: View {
    let month: CalendarMonth
    let today: LocalDay
    /// One colour for each day so far. Days still to come are drawn as an outline.
    let colours: [Color]
    let open: (LocalDay) -> Void

    private static let gap: CGFloat = 2

    var body: some View {
        GeometryReader { geometry in
            let cell = (geometry.size.width - 6 * Self.gap) / 7
            let step = cell + Self.gap
            Canvas { context, _ in
                for index in 0..<LocalDay.daysIn(month: month.month, year: month.year) {
                    let place = index + month.leadingBlanks
                    let rect = CGRect(x: CGFloat(place % 7) * step, y: CGFloat(place / 7) * step, width: cell, height: cell)
                    let path = Path(roundedRect: rect, cornerRadius: cell * 0.22)
                    if index < colours.count {
                        context.fill(path, with: .color(colours[index]))
                    } else {
                        context.stroke(Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: cell * 0.22), with: .color(Color(.separator)), lineWidth: 0.5)
                    }
                    if month.first.adding(days: index) == today {
                        context.stroke(Path(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: cell * 0.22), with: .color(.primary), lineWidth: 1.5)
                    }
                }
            }
            .contentShape(.rect)
            .onTapGesture { location in
                let place = Int(location.y / step) * 7 + min(Int(location.x / step), 6)
                let index = place - month.leadingBlanks
                if colours.indices.contains(index) { open(month.first.adding(days: index)) }
            }
        }
        // Six rows for every month, so the months line up.
        .aspectRatio(7.0 / 6.0, contentMode: .fit)
    }
}
