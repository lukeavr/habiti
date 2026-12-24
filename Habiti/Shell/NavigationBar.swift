import SwiftUI

/// The bottom navigation bar on iPhone and in narrow iPad windows (NAV-11).
///
/// Habiti draws it, because Apple's tab bar always sizes itself to its tabs on iOS 27: a test on the
/// simulator showed that `itemPositioning`, `itemWidth`, `itemSpacing` and a wider container all leave
/// its width the same, and a width that is forced on it goes back at the next layout (NB7). This one
/// has the same Liquid Glass, size, sliding disc, taps, drags and VoiceOver tabs.
struct NavigationBar: View {
    /// The bar's height, the same as Apple's and as the + button's.
    static let height: CGFloat = 62

    let width: CGFloat
    let selection: AppTab
    /// A tap on an option, or the disc let go over one. It is also called for the selected option.
    let select: (AppTab) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the disc is: 0 on the first option, 2 on the last.
    @State private var disc: CGFloat = 1
    /// True while a finger moves the disc.
    @State private var isDragging = false
    /// How much larger the bar is while a finger holds the disc (NAV-16). On Habits this leaves a little of
    /// the 8 points between the bar and the + button.
    private static let heldScale: CGFloat = 1.04
    /// The option under a finger that hasn't moved.
    @State private var pressed: AppTab?

    var body: some View {
        // Two separate animations meet here: the bar's width and the disc's place. Each is worked out for
        // every frame on its own, so that neither changes the pace of the other.
        AnimatedValue(value: width) { width in
            AnimatedValue(value: disc) { disc in
                NavigationBarContent(width: width, disc: disc, isLifted: isHeld)
                    .transaction { $0.animation = nil }
            }
        }
        // This frame can be narrower than what is drawn while the width animates. The extra goes to the right,
        // so the left edge never moves (NAV-11).
        .frame(width: width, height: Self.height, alignment: .leading)
        // Its own animation, so that the width and the disc keep theirs.
        .animation(.spring(duration: 0.3, bounce: 0.2)) { bar in
            bar.scaleEffect(isHeld && !reduceMotion ? Self.heldScale : 1)
        }
        .overlay { options }
        // A finger that moves takes the disc along. That cancels the tap on the option it started on.
        .coordinateSpace(.named(Self.space))
        .highPriorityGesture(drag)
        .onChange(of: selection, initial: true) { old, new in
            guard !isDragging else { return }
            let place = CGFloat(AppTab.screens.firstIndex(of: new) ?? 1)
            if old == new { disc = place } else { withAnimation(discAnimation) { disc = place } }
        }
    }

    /// Whether a finger holds or moves the disc.
    private var isHeld: Bool {
        #if DEBUG
        // For a screenshot of the bar as it is under a finger.
        if ProcessInfo.processInfo.arguments.contains("-heldBar") { return true }
        #endif
        return isDragging || pressed != nil
    }

    private var discAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.2)
    }

    private static let space = "navigationBar"

    /// A finger that starts on the bar and moves takes the disc along, and selects the option where it lets
    /// go.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.space))
            .onChanged { value in
                let place = min(max(place(at: value.location.x), 0), CGFloat(AppTab.screens.count - 1))
                if isDragging {
                    disc = place
                } else {
                    isDragging = true
                    withAnimation(.spring(duration: 0.2)) { disc = place }
                }
            }
            .onEnded { value in
                let index = min(max(Int(place(at: value.location.x).rounded()), 0), AppTab.screens.count - 1)
                let tab = AppTab.screens[index]
                withAnimation(discAnimation) {
                    isDragging = false
                    disc = CGFloat(index)
                }
                // Letting the disc go where it started isn't a tap on the option.
                if tab != selection { select(tab) }
            }
    }

    /// Which option is under a point, with 0 in the middle of the first.
    private func place(at x: CGFloat) -> CGFloat {
        (x - NavigationBarContent.firstCentre) / NavigationBarContent.step(width: width)
    }

    /// The three options that are tapped, and that VoiceOver reads as tabs. Together they cover the whole bar.
    private var options: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.screens, id: \.self) { tab in
                Button {
                    select(tab)
                } label: {
                    Color.clear.contentShape(.rect)
                }
                .buttonStyle(PressReporting { isPressed in
                    withAnimation(.easeOut(duration: 0.15)) {
                        if isPressed { pressed = tab } else if pressed == tab { pressed = nil }
                    }
                })
                .accessibilityLabel(Text(tab.title))
                .accessibilityAddTraits(tab == selection ? .isSelected : [])
                .accessibilityIdentifier("tab.\(tab)")
                // At large text sizes, holding an option shows it large in the middle of the screen, as
                // Apple's bar does.
                .accessibilityShowsLargeContentViewer {
                    Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) }
                }
            }
        }
        .clipShape(.capsule)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityIdentifier("navigationBar")
    }
}

/// Draws nothing itself, and says when the button is held down.
private struct PressReporting: ButtonStyle {
    let changed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, isPressed in changed(isPressed) }
    }
}

extension AppTab {
    var title: LocalizedStringKey {
        switch self {
        case .statistics: return "Statistics"
        case .habits: return "Habits"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .statistics: return "chart.bar.fill"
        case .habits: return "checkmark.circle.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// The bar for one width and one place of the disc.
private struct NavigationBarContent: View {
    let width: CGFloat
    let disc: CGFloat
    /// The disc grows and turns to clear glass under a finger.
    let isLifted: Bool

    @Environment(\.colorSchemeContrast) private var contrast

    // The measurements of Apple's bar on iOS 27.
    private static let inset: CGFloat = 4
    private static let discSize = CGSize(width: 94, height: 54)
    /// How much larger the disc is under a finger.
    private static let liftedScale: CGFloat = 1.12

    /// The middle of the first option.
    static let firstCentre = inset + discSize.width / 2

    /// The distance between the middles of two options. All extra width of the bar goes between them.
    static func step(width: CGFloat) -> CGFloat {
        max((width - 2 * firstCentre) / CGFloat(AppTab.screens.count - 1), 1)
    }

    var body: some View {
        let centre = CGPoint(x: Self.firstCentre + disc * Self.step(width: width), y: NavigationBar.height / 2)
        ZStack {
            // At rest the disc is a soft grey capsule, as in Apple's bar.
            discShape
                .foregroundStyle(Color.primary.opacity(isLifted ? 0.03 : contrast == .increased ? 0.16 : 0.09))
                .position(centre)
            options
                .foregroundStyle(Color.primary)
                .mask {
                    Rectangle()
                        .overlay { discShape.position(centre).blendMode(.destinationOut) }
                        .compositingGroup()
                }
            if !isLifted { accentOptions(at: centre) }
        }
        .frame(width: width, height: NavigationBar.height)
        .glassEffect(.regular, in: .capsule)
        .overlay {
            if isLifted {
                Color.clear
                    .frame(width: Self.discSize.width, height: Self.discSize.height)
                    .glassEffect(.clear, in: .capsule)
                    .scaleEffect(Self.liftedScale)
                    .position(centre)
                    .transition(.opacity)
                // Over the clear glass, because glass blurs and bends what lies under it.
                accentOptions(at: centre)
            }
        }
        .accessibilityHidden(true)
    }

    private var discShape: some View {
        Capsule()
            .frame(width: Self.discSize.width, height: Self.discSize.height)
            .scaleEffect(isLifted ? Self.liftedScale : 1)
    }

    /// The part of the options at the disc has the accent colour, so the colour moves with it.
    private func accentOptions(at centre: CGPoint) -> some View {
        options
            .foregroundStyle(Color.habitiAccent)
            .mask { discShape.position(centre) }
    }

    private var options: some View {
        ZStack {
            ForEach(Array(AppTab.screens.enumerated()), id: \.element) { index, tab in
                VStack(spacing: 3) {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 20, weight: .medium))
                        .frame(height: 26)
                    Text(tab.title)
                        .font(.system(size: 10, weight: .semibold))
                }
                .fixedSize()
                .position(x: Self.firstCentre + CGFloat(index) * Self.step(width: width), y: NavigationBar.height / 2)
            }
        }
    }
}

/// Draws its content for every step of an animated number.
struct AnimatedValue<Content: View>: View, @MainActor Animatable {
    var value: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View { content(value) }
}
