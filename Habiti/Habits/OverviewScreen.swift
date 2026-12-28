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

    init(id: Int) {
        self.init(year: id / 12, month: id % 12 + 1)
    }

    var first: LocalDay { LocalDay(year: year, month: month, day: 1)! }
    var last: LocalDay { first.adding(days: LocalDay.daysIn(month: month, year: year) - 1) }

    /// The empty cells before the 1st, with weeks starting on the user's first day (DAY-05).
    var leadingBlanks: Int {
        WeekStart.fixed(HabitCalendar.weekStart).startOfWeek(containing: first).days(until: first)
    }

    var weekCount: Int { (leadingBlanks + LocalDay.daysIn(month: month, year: year) + 6) / 7 }

    /// "December 2026".
    var title: String { first.date.formatted(.dateTime.month(.wide).year()) }
    /// "Dec 2026", above the grid in Month view (NAV-08).
    var label: String { first.date.formatted(.dateTime.month(.abbreviated).year()) }
    /// "Dec".
    var shortTitle: String { first.date.formatted(.dateTime.month(.abbreviated)) }

    /// Every month from the one holding `first` to the one holding `last`.
    static func months(from first: LocalDay, through last: LocalDay) -> [CalendarMonth] {
        let start = CalendarMonth(first).id, end = max(CalendarMonth(last).id, start)
        return (start...end).map { CalendarMonth(id: $0) }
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

    /// The outline of today. On a filled day the accent colour wouldn't show.
    @MainActor static func outline(_ overview: DayOverview) -> Color {
        overview.dueCount > 0 && overview.shading == .all ? .primary : .habitiAccent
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

/// The card behind each week, month and year (WK-04): the same frosting as the habit rows of Day view, so that
/// the shading and the text don't depend on the part of the wallpaper behind them.
private struct PeriodCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Color.habitiHabitCard, in: .rect(cornerRadius: 22, style: .continuous))
            .onCard()
    }
}

/// What the shading means, above the days of Month and Year view.
private struct ShadingKey: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("None").padding(.trailing, 2)
            ForEach([DayScore.Shading.none, .some, .most, .all], id: \.self) { shading in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(HeatMapColour.fill(shading))
                    .frame(width: 12, height: 12)
            }
            Text("All done").padding(.leading, 2)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(Color.habitiSecondary)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // VoiceOver reads how many habits were done on each day.
        .accessibilityHidden(true)
    }
}

/// The Week, Month and Year views: stacked periods with the newest at the bottom (spec 4.5 to 4.7).
struct OverviewScreen: View {
    let period: HabitsPeriod

    var body: some View {
        // A new scroll position, and new places on the screen, for each view.
        OverviewList(period: period).id(period)
    }
}

/// Where each period is on the screen. A plain class, so recording positions while scrolling doesn't
/// redraw the view.
private final class PeriodPlaces {
    var places: [Int: ClosedRange<CGFloat>] = [:]
    var visible: ClosedRange<CGFloat> = 0...0
    var atStart = false

    /// Periods out of view don't report where they are, so one recorded on the wrong side of this one
    /// is out of date, and is forgotten until it is laid out again.
    func set(_ place: ClosedRange<CGFloat>, for id: Int) {
        places = places.filter {
            $0.key < id ? $0.value.upperBound <= place.lowerBound + 1 : $0.value.lowerBound >= place.upperBound - 1
        }
        places[id] = place
    }

    /// The period the heading names (NAV-09).
    var inView: Int? {
        PeriodInView.choose(
            places.map { .init(id: $0.key, top: $0.value.lowerBound, bottom: $0.value.upperBound) },
            top: visible.lowerBound, bottom: visible.upperBound, atStart: atStart
        )
    }
}

private struct OverviewList: View {
    let period: HabitsPeriod

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var places = PeriodPlaces()

    private static let endID = "end"

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = settings.clock.habitDay(containing: context.date)
            let first = min(Overviews.firstDay(of: store.trackedHabits()) ?? today, today)
            let last = OverviewPeriod(period, containing: today).id
            // YR-03: a year before the first habit isn't shown.
            let ids = Array(stride(from: OverviewPeriod(period, containing: first).id, through: last, by: period == .week ? 7 : 1))
            let bar = sizeClass == .compact ? RootView.barInset : 0
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 16) {
                        ForEach(ids, id: \.self) { id in
                            Group {
                                switch period {
                                case .week: WeekBars(start: LocalDay(number: id), today: today)
                                case .month: MonthHeatMap(month: CalendarMonth(id: id), today: today)
                                case .day, .year: YearHeatMap(year: id, today: today)
                                }
                            }
                            .modifier(PeriodCard())
                            .onGeometryChange(for: ClosedRange<CGFloat>.self) { proxy in
                                let frame = proxy.frame(in: .global)
                                return frame.minY...max(frame.maxY, frame.minY)
                            } action: { place in
                                places.set(place, for: id)
                                updateInView()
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
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { proxy in
                    // The space between the top bar and the navigation bar, which is at the top on iPad.
                    let frame = proxy.frame(in: .global)
                    return frame.minY...max(frame.maxY - bar, frame.minY)
                } action: { visible in
                    places.visible = visible
                    updateInView()
                }
                .modifier(ScrollTicks())
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height > geometry.containerSize.height && geometry.contentOffset.y + geometry.contentInsets.top < 1
                } action: { _, atStart in
                    places.atStart = atStart
                    updateInView()
                }
                .onChange(of: shell.scrollToNowToken) {
                    withAnimation(.snappy) { proxy.scrollTo(Self.endID, anchor: .bottom) }
                }
            }
        }
    }

    private func updateInView() {
        guard let id = places.inView else { return }
        let found = OverviewPeriod(period, id: id)
        if shell.overviewInView != found { shell.overviewInView = found }
    }
}

/// The glass callout of a long press: "Tuesday, 3 of 4 habits done" (WK-02).
private struct DayCallout: ViewModifier {
    let overview: DayOverview
    let today: LocalDay
    @State private var shown = false
    @Environment(ShellState.self) private var shell
    @Environment(HabitStore.self) private var store
    @Environment(AppSettings.self) private var settings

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
                        .onCard()
                }
                .onChange(of: shown) { _, isShown in
                    if isShown { store.feedback.play(.selection, settings: settings) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(Wording.dayLabel(overview)))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { shell.openDay(overview.day) }
                .accessibilityIdentifier("overview.\(overview.day)")
        }
    }
}

/// One week: seven bars filled to the day score, with the dates above and the days below (WK-01, WK-03). At
/// accessibility text sizes the bars become a list (ACC-01).
private struct WeekBars: View {
    let start: LocalDay
    let today: LocalDay
    @Environment(HabitStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize { list } else { bars }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Wording.dayRange(start...start.adding(days: 6)))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(0..<7, id: \.self) { index in
                let day = start.adding(days: index)
                let overview = store.overview(of: day, today: today)
                VStack(alignment: .leading, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text(Wording.shortDate(day))
                            Spacer(minLength: 8)
                            Text(score(overview)).foregroundStyle(Color.habitiSecondary)
                        }
                        VStack(alignment: .leading) {
                            Text(Wording.shortDate(day))
                            Text(score(overview)).foregroundStyle(Color.habitiSecondary)
                        }
                    }
                    .font(.body.weight(day == today ? .bold : .regular))
                    if day <= today {
                        CompletionBar(share: overview.score ?? 0)
                    }
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(DayCallout(overview: overview, today: today))
            }
        }
    }

    private func score(_ overview: DayOverview) -> String {
        if overview.day > today { return "" }
        return overview.dueCount == 0 ? String(localized: "Nothing due") : String(localized: "\(overview.doneCount) of \(overview.dueCount) done")
    }

    private var bars: some View {
        let days = (0..<7).map { store.overview(of: start.adding(days: $0), today: today) }
        let perfect = days.count(where: \.isPerfect)
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    dates
                    Spacer(minLength: 8)
                    if perfect > 0 { perfectDays(perfect) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    dates
                    if perfect > 0 { perfectDays(perfect) }
                }
            }
            HStack(spacing: 8) {
                ForEach(days, id: \.day) { overview in
                    VStack(spacing: 6) {
                        bar(overview)
                        VStack(spacing: 1) {
                            Text(Wording.weekdayLetter(overview.day.weekday))
                                .font(.caption.weight(overview.day == today ? .bold : .medium))
                                .foregroundStyle(overview.day == today ? Color.primary : Color.habitiSecondary)
                            Text(verbatim: "\(overview.day.day)")
                                .font(.footnote.weight(overview.day == today ? .bold : .semibold).monospacedDigit())
                        }
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(DayCallout(overview: overview, today: today))
                }
            }
        }
    }

    private var dates: some View {
        Text(Wording.dayRange(start...start.adding(days: 6)))
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private func perfectDays(_ count: Int) -> some View {
        Text("\(count) perfect days")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color.habitiSecondary)
    }

    private static let barHeight: CGFloat = 232

    private func bar(_ overview: DayOverview) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let filled = Self.barHeight * (overview.score ?? 0)
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            Rectangle()
                .fill(HeatMapColour.fill(overview.shading))
                .frame(height: filled)
        }
        .frame(height: Self.barHeight)
        .background(Color.habitiAccent.opacity(overview.dueCount == 0 ? 0.04 : 0.1))
        .overlay(alignment: .bottom) {
            if overview.dueCount > 0 {
                // Just above the filled part, or at the top of it when there is no room.
                let isInside = filled > Self.barHeight - 26
                Text(verbatim: "\(overview.doneCount)/\(overview.dueCount)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(isInside && overview.shading == .all ? Color.white : Color.primary)
                    .frame(height: 20)
                    .padding(.bottom, isInside ? filled - 24 : filled + 2)
            }
        }
        .clipShape(shape)
        .overlay {
            if overview.day == today { shape.strokeBorder(HeatMapColour.outline(overview), lineWidth: 2) }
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
            ViewThatFits(in: .horizontal) {
                HStack {
                    label
                    Spacer(minLength: 8)
                    ShadingKey()
                }
                VStack(alignment: .leading, spacing: 6) {
                    label
                    ShadingKey()
                }
            }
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

    private var label: some View {
        Text(month.label)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func cell(_ overview: DayOverview) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(overview.day > today ? Color.clear : HeatMapColour.fill(overview))
            .frame(height: 44)
            .overlay {
                Text(verbatim: "\(overview.day.day)")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    // The cells don't grow, so neither do the numbers past the point where two digits fit
                    // (ACC-01). VoiceOver reads each day in full.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(numberColour(overview))
            }
            .overlay {
                if overview.day == today { shape.strokeBorder(HeatMapColour.outline(overview), lineWidth: 2) }
            }
            .modifier(DayCallout(overview: overview, today: today))
    }

    private func numberColour(_ overview: DayOverview) -> Color {
        if overview.day > today { return .habitiSecondary }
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
    /// The width of the year's grid.
    @State private var width: CGFloat = 0
    @Environment(Appearance.self) private var appearance

    /// YR-02: three months in a row, two with larger text sizes, and four on an iPad in landscape
    /// (IPD-02).
    private var columnCount: Int {
        if typeSize.isAccessibilitySize { return 2 }
        return width > 700 && appearance.windowSize.width > appearance.windowSize.height ? 4 : 3
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: columnCount)
        VStack(alignment: .leading, spacing: 12) {
            // The heading names the year, so the card doesn't (NAV-08). VoiceOver still announces each one.
            ShadingKey()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(year)"))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(1...12, id: \.self) { month in
                    miniMonth(CalendarMonth(year: year, month: month))
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func miniMonth(_ month: CalendarMonth) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(month.shortTitle)
                .font(.caption.weight(.semibold))
            // A single drawing for each month: 365 separate views would make scrolling slow.
            MiniMonth(month: month, today: today, colours: colours(month), outline: HeatMapColour.outline(store.overview(of: today, today: today))) { day in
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
    /// The outline of today.
    let outline: Color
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
                        context.stroke(Path(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: cell * 0.22), with: .color(outline), lineWidth: 1.5)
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
