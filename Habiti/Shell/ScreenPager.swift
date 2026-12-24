import HabitiCore
import SwiftUI
import UIKit

/// Where Statistics and Settings are, and what moves them (NAV-13 to NAV-15).
///
/// While a finger pulls, the screens are exactly where the finger is. When it lifts, they carry on at the
/// same speed. Habiti works out their place for every frame that the screen shows, at up to 120 a second,
/// or 60 in Low Power Mode. Only the small views that place the screens read it, so nothing inside the
/// screens is drawn again while they move.
@MainActor
@Observable
final class PagerMotion {
    /// How far each screen covers Habits, from 0 to 1.
    private(set) var statistics = 0.0
    private(set) var settings = 0.0
    /// How far the contents of the last screen are pulled past the end, in points.
    private(set) var pull = 0.0

    /// The radius of the window's corners, as iOS gives it.
    var cornerRadius: CGFloat = 0

    /// The screen that is on its way, or has arrived.
    @ObservationIgnored private(set) var destination: AppTab = .habits
    @ObservationIgnored let meter = SwipeMeter()

    @ObservationIgnored private var glides: (statistics: Glide, settings: Glide, pull: Glide)?
    /// Runs from the first picture after the finger lifts, so that the screens never skip ahead.
    @ObservationIgnored private var clock = GlideClock()
    @ObservationIgnored private var ticker: FrameTicker?
    /// The pull in progress: the place and the finger's movement when it began.
    @ObservationIgnored private var drag: (start: Double, moved: CGFloat)?

    private var cover: ScreenCover { ScreenCover(statistics: statistics, settings: settings) }

    static func place(of tab: AppTab) -> Double {
        switch tab {
        case .statistics: return 1
        case .habits: return 0
        case .settings: return -1
        }
    }

    /// A finger starts to pull. It takes over from wherever the screens are, also while they still move.
    ///
    /// - Parameter moved: How far the finger has moved already. The screens start from where they are, so
    ///   that they don't jump by that distance.
    /// - Returns: False on the way from Statistics to Settings or back, which finishes first.
    @discardableResult
    func beginDrag(moved: CGFloat) -> Bool {
        guard !cover.isCrossing else { return false }
        drag = (cover.place, moved)
        glides = nil
        startFrames()
        return true
    }

    func drag(to moved: CGFloat, width: CGFloat) {
        guard let drag else { return }
        let share = Double((moved - drag.moved) / max(width, 1))
        let (cover, past) = ScreenCover.pulled(from: drag.start, by: share, rest: Self.place(of: destination))
        show(cover, pull: Self.rubberBand(past * width, width: width))
    }

    /// Lets the screens carry on to their place.
    ///
    /// - Parameter velocity: The finger's speed when it lifted, in screen widths a second.
    func settle(to tab: AppTab, velocity: Double = 0) {
        let wasPulled = drag != nil
        drag = nil
        destination = tab
        let speed = wasPulled ? velocity : 0
        let place = Self.place(of: tab)
        let goal = ScreenCover(statistics: max(place, 0), settings: max(-place, 0))
        // The finger moves the screen that is partly over Habits, or the one that is about to be.
        let movesStatistics = cover.place > 0 || cover.place == 0 && speed > 0
        glides = (
            Glide(from: statistics, to: goal.statistics, velocity: movesStatistics && statistics != goal.statistics ? speed : 0, isPulled: wasPulled),
            Glide(from: settings, to: goal.settings, velocity: !movesStatistics && settings != goal.settings ? -speed : 0, isPulled: wasPulled),
            Glide(from: pull, to: 0, isPulled: wasPulled)
        )
        clock = GlideClock()
        startFrames()
        meter.lift()
    }

    /// Changes screen at once. With Reduce Motion on, the caller makes this a cross-fade.
    func jump(to tab: AppTab) {
        drag = nil
        glides = nil
        stopFrames()
        destination = tab
        let place = Self.place(of: tab)
        show(ScreenCover(statistics: max(place, 0), settings: max(-place, 0)), pull: 0)
    }

    private func show(_ cover: ScreenCover, pull: Double) {
        // A glide can start away from its place, but a screen never leaves the edge that it came from.
        let statistics = min(max(cover.statistics, 0), 1)
        let settings = min(max(cover.settings, 0), 1)
        if self.statistics != statistics { self.statistics = statistics }
        if self.settings != settings { self.settings = settings }
        if self.pull != pull { self.pull = pull }
    }

    // MARK: Frames

    private func startFrames() {
        guard ticker == nil else { return }
        meter.begin()
        ticker = FrameTicker { [weak self] link in self?.frame(link) }
    }

    private func stopFrames() {
        guard ticker != nil else { return }
        ticker?.stop()
        ticker = nil
        meter.end()
    }

    private func frame(_ link: CADisplayLink) {
        meter.count(link)
        guard let glides else { return }
        // Where the screens are at the moment this frame shows.
        let time = clock.advance(to: link.targetTimestamp, interval: link.targetTimestamp - link.timestamp)
        if glides.statistics.isDone(at: time), glides.settings.isDone(at: time), glides.pull.isDone(at: time) {
            self.glides = nil
            show(ScreenCover(statistics: glides.statistics.target, settings: glides.settings.target), pull: 0)
            stopFrames()
        } else {
            show(
                ScreenCover(statistics: glides.statistics.value(at: time), settings: glides.settings.value(at: time)),
                pull: glides.pull.value(at: time)
            )
        }
    }

    /// A resistance that grows with distance, like the ends of a Home Screen.
    private static func rubberBand(_ distance: CGFloat, width: CGFloat) -> Double {
        let limit = width * 0.12
        let resisted = limit * (1 - 1 / (abs(distance) / limit * 0.55 + 1))
        return Double(distance < 0 ? -resisted : resisted)
    }
}

/// Calls back for every frame that the screen shows.
@MainActor
private final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private let onFrame: (CADisplayLink) -> Void

    init(onFrame: @escaping (CADisplayLink) -> Void) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The link holds on to the ticker until this.
    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) { onFrame(link) }
}

/// Counts the frames that a swipe misses, for the feedback lab.
@MainActor
@Observable
final class SwipeMeter {
    struct Result: Equatable {
        var frames = 0
        var missed = 0
        var rate = 0
        /// How long the first picture after the lift took, in milliseconds.
        var start = 0
    }

    var isOn = false
    private(set) var last: Result?

    @ObservationIgnored private var current = Result()
    @ObservationIgnored private var nextFrame: CFTimeInterval?
    @ObservationIgnored private var shortest: CFTimeInterval = 1
    @ObservationIgnored private var liftedAt: CFTimeInterval?

    /// The finger lifts, or a tab is tapped.
    func lift() { liftedAt = CACurrentMediaTime() }

    func begin() {
        current = Result()
        nextFrame = nil
        shortest = 1
    }

    func count(_ link: CADisplayLink) {
        let interval = link.targetTimestamp - link.timestamp
        guard interval > 0 else { return }
        if let liftedAt {
            current.start = Int(((link.targetTimestamp - liftedAt) * 1_000).rounded())
            self.liftedAt = nil
        }
        current.frames += 1
        shortest = min(shortest, interval)
        // A frame that starts later than the one before it promised means that some were skipped.
        if let nextFrame { current.missed += max(Int(((link.timestamp - nextFrame) / interval).rounded()), 0) }
        nextFrame = link.targetTimestamp
    }

    func end() {
        guard isOn, current.frames > 0 else { return }
        current.rate = Int((1 / shortest).rounded())
        last = current
    }
}

/// The result of the last swipe, at the top of the screen while the switch in the feedback lab is on.
struct SwipeMeterLabel: View {
    let meter: SwipeMeter

    var body: some View {
        if meter.isOn {
            Text(text)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.black.opacity(0.75), in: .capsule)
                .allowsHitTesting(false)
                .accessibilityIdentifier("swipeMeter")
        }
    }

    private var text: String {
        guard let last = meter.last else { return String(localized: "Swipe between screens") }
        return String(localized: "\(last.frames) frames, \(last.missed) missed, \(last.rate) a second, \(last.start) ms to start")
    }
}

/// The window that the screens fill, and the shape of its corners.
struct PagerFrame: Equatable {
    /// The size of the whole window, bars included.
    var window: CGSize
    var insets: EdgeInsets
    /// How far the contents of a screen start below the safe area: under iPad's tab bar (IPD-01).
    var contentTop: CGFloat
    var cornerRadius: CGFloat
}

/// The outline of the window, drawn from a view that fills only its safe area.
private struct WindowShape: Shape {
    let frame: PagerFrame

    func path(in rect: CGRect) -> Path {
        let window = CGRect(origin: CGPoint(x: rect.minX - frame.insets.leading, y: rect.minY - frame.insets.top), size: frame.window)
        guard frame.cornerRadius > 0 else { return Path(window) }
        return Path(roundedRect: window, cornerRadius: frame.cornerRadius, style: .continuous)
    }
}

/// The three main screens. Habits stays where it is, and Statistics and Settings are pulled over it from
/// the left and the right, with the corners of the device (NAV-13).
struct ScreenPager: View {
    let motion: PagerMotion
    let frame: PagerFrame
    let selection: AppTab

    var body: some View {
        ZStack {
            ScreenPane(tab: .habits, motion: motion, frame: frame, isSelected: selection == .habits) { HabitsScreen() }
            if PaneTrial.number != 5 {
            ScreenPane(tab: .statistics, motion: motion, frame: frame, isSelected: selection == .statistics) { StatisticsScreen() }
            ScreenPane(tab: .settings, motion: motion, frame: frame, isSelected: selection == .settings) { SettingsScreen() }
            }
        }
    }
}

/// One main screen, with its own background.
private struct ScreenPane<Content: View>: View {
    let tab: AppTab
    let motion: PagerMotion
    let frame: PagerFrame
    let isSelected: Bool
    private let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openPage = OpenPage()

    init(tab: AppTab, motion: PagerMotion, frame: PagerFrame, isSelected: Bool, @ViewBuilder content: () -> Content) {
        self.tab = tab
        self.motion = motion
        self.frame = frame
        self.isSelected = isSelected
        self.content = content()
    }

    /// How much of Habits the screen covers.
    private var cover: Double {
        switch tab {
        case .statistics: return motion.statistics
        case .habits: return 1
        case .settings: return motion.settings
        }
    }

    /// Past the end, only the contents give way. The screen itself stays, so that no edge shows (SP12).
    private var pull: CGFloat {
        switch tab {
        case .statistics: return max(motion.pull, 0)
        case .habits: return 0
        case .settings: return min(motion.pull, 0)
        }
    }

    var body: some View {
        let cover = cover
        let away = frame.window.width * (1 - cover) * (tab == .statistics ? -1 : 1)
        let x = reduceMotion ? 0 : away
        let shape = WindowShape(frame: tab == .habits ? squareFrame : frame)
        // The shadow and the line fade as the screen arrives, so that nothing is left at its corners, and as
        // it leaves, so that nothing is left at the sides of Habits.
        let edge = reduceMotion || tab == .habits ? 0 : min((1 - cover) * 8, cover * 16, 1)
        content
            .environment(\.isOverWallpaper, true)
            .environment(\.openPage, openPage)
            .padding(.top, frame.contentTop)
            .offset(x: pull)
            .background(alignment: .topLeading) {
                if PaneTrial.number != 1 { ScreenBacking(tab: tab, openPage: openPage)
                    .frame(width: frame.window.width, height: frame.window.height)
                    // The wallpaper stays still while the screen slides over it (BG-08).
                    .offset(x: -frame.insets.leading - x, y: -frame.insets.top)
                    .accessibilityHidden(true) }
            }
            .modifier(PaneTrial.Clip(shape: shape))
            .background {
                if tab != .habits && PaneTrial.number != 4 {
                    EdgeShadow(frame: frame)
                        .opacity(edge)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if tab != .habits && PaneTrial.number != 4 {
                    EdgeLine(shape: shape)
                        .opacity(edge)
                }
            }
            .offset(x: x)
            .opacity(reduceMotion ? cover : 1)
            .allowsHitTesting(isSelected)
            .accessibilityHidden(!isSelected)
    }

    /// Habits never moves, so the device rounds its corners.
    private var squareFrame: PagerFrame {
        var frame = frame
        frame.cornerRadius = 0
        return frame
    }
}

/// TEMPORARY: finds what hides the screens from accessibility hit tests.
enum PaneTrial {
    nonisolated static let number = UserDefaults.standard.integer(forKey: "paneTrial")
    fileprivate struct Clip: ViewModifier {
        let shape: WindowShape
        func body(content: Content) -> some View {
            switch PaneTrial.number {
            case 2: content
            case 3: content.clipShape(shape).contentShape(.accessibility, Rectangle())
            case 8: content.clipped()
            case 9: content.mask { shape }
            default: content.clipShape(shape)
            }
        }
    }
}

/// The background of a main screen: the wallpaper with the frosting of what the screen shows (BG-09), or
/// the colours of iOS.
private struct ScreenBacking: View {
    let tab: AppTab
    let openPage: OpenPage

    @Environment(Appearance.self) private var appearance
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        if !appearance.showsWallpaper {
            Color(tab == .habits ? .systemBackground : .systemGroupedBackground)
        } else if tab == .settings && horizontalSizeClass == .regular {
            // On iPad the list and the open page are side by side (IPD-03).
            WallpaperPicture(level: .main)
                .overlay {
                    WallpaperPicture(level: .page)
                        .mask(alignment: .trailing) {
                            Rectangle().padding(.leading, SettingsScreen.listWidth)
                        }
                }
        } else {
            WallpaperPicture(level: openPage.isOpen ? .page : tab == .habits ? .habits : .main)
        }
    }
}

/// A thin line along the edge of a moving screen. Without a wallpaper, two screens can have the same
/// colour, so the line is what shows the edge.
private struct EdgeLine: View {
    let shape: WindowShape
    @Environment(Appearance.self) private var appearance

    var body: some View {
        if !appearance.showsWallpaper {
            shape
                .stroke(Color(.separator), lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The soft shadow around a moving screen. Its outline is given to iOS, which would otherwise work it out
/// from the whole screen for every frame.
private struct EdgeShadow: UIViewRepresentable {
    let frame: PagerFrame

    func makeUIView(context: Context) -> ShadowView {
        let view = ShadowView()
        view.isUserInteractionEnabled = false
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.3
        view.layer.shadowRadius = 14
        view.layer.shadowOffset = .zero
        return view
    }

    func updateUIView(_ view: ShadowView, context: Context) {
        let window = CGRect(origin: CGPoint(x: -frame.insets.leading, y: -frame.insets.top), size: frame.window)
        guard view.outline != window || view.radius != frame.cornerRadius else { return }
        view.outline = window
        view.radius = frame.cornerRadius
        view.layer.shadowPath = UIBezierPath(roundedRect: window, cornerRadius: frame.cornerRadius).cgPath
    }

    final class ShadowView: UIView {
        var outline: CGRect = .zero
        var radius: CGFloat = 0
    }
}

/// Reads the radius of the window's corners from iOS: those of the display when the app fills it, and
/// those of the window on iPad (NAV-13). Zero on a display with square corners.
struct CornerProbe: UIViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.cornerConfiguration = .corners(radius: .containerConcentric())
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onChange = onChange
        view.setNeedsLayout()
    }

    final class ProbeView: UIView {
        var onChange: ((CGFloat) -> Void)?
        private var reported: CGFloat?

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        private func report() {
            guard window != nil, bounds.width > 0 else { return }
            let radius = effectiveRadius(corner: .topLeft)
            guard radius != reported else { return }
            reported = radius
            // Not while SwiftUI is still laying out.
            DispatchQueue.main.async { [weak self] in self?.onChange?(radius) }
        }
    }
}
