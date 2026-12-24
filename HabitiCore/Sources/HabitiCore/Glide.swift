import Foundation

/// The movement of a screen after the finger lifts (NAV-15): it carries on at the speed it had, gathers speed
/// gently, slows down and stops at its place without going past it.
///
/// It is a spring without a bounce whose pull builds up from nothing, so the speed never changes suddenly. The
/// faster the finger was, the stiffer the spring, so a flick arrives sooner than a slow swipe.
public struct Glide: Sendable, Hashable {
    public let target: Double
    private let distance: Double
    private let velocity: Double
    private let stiffness: Double

    /// After a tap, a screen covers 99% of its way in about 0.35 seconds.
    private static let tapStiffness = 24.0
    /// After a slow pull it takes about 0.5 seconds, so that it doesn't dash away from the finger.
    private static let pullStiffness = 17.0
    /// Closer than this counts as arrived: about a fifth of a point on an iPhone.
    private static let tolerance = 0.0005

    /// - Parameters:
    ///   - velocity: How fast the value changes when the finger lifts, in units a second.
    ///   - isPulled: Whether a finger moved the screen until now.
    public init(from start: Double, to target: Double, velocity: Double = 0, isPulled: Bool = false) {
        self.target = target
        distance = start - target
        self.velocity = velocity
        let rest = isPulled ? Self.pullStiffness : Self.tapStiffness
        // Twice the share of the way that the finger covers in a second is what keeps it from going past.
        stiffness = velocity * distance < 0 ? rest + 2 * abs(velocity / distance) : rest
    }

    /// Where the screen is, `time` seconds after the finger lifted.
    public func value(at time: Double) -> Double {
        let time = max(time, 0)
        let speed = velocity + stiffness * distance
        let build = stiffness * velocity + stiffness * stiffness * distance / 2
        return target + (distance + speed * time + build * time * time) * exp(-stiffness * time)
    }

    public func isDone(at time: Double) -> Bool {
        // A screen that is moving away can pass close to its place on the way out.
        time * stiffness > 2 && abs(value(at: time) - target) < Self.tolerance || distance == 0 && velocity == 0
    }
}

/// How long a movement has been going on, counted in the pictures that the screen shows (NAV-15).
///
/// The clock on the wall would run on while the app is busy, and the screen would then skip ahead to catch up.
/// This one starts with the first picture, and moves on by two pictures at most when some were missed.
public struct GlideClock: Sendable, Hashable {
    public private(set) var elapsed = 0.0
    private var last: Double?

    public init() {}

    /// - Parameters:
    ///   - moment: When the next picture shows, in seconds.
    ///   - interval: The time between two pictures.
    /// - Returns: How far into the movement that picture is.
    public mutating func advance(to moment: Double, interval: Double) -> Double {
        let passed = last.map { moment - $0 } ?? interval
        last = moment
        elapsed += min(max(passed, 0), interval * 2)
        return elapsed
    }
}

/// How far Statistics and Settings are pulled over Habits (NAV-13): 0 is off the screen, 1 covers it.
public struct ScreenCover: Sendable, Hashable {
    public var statistics: Double
    public var settings: Double

    public init(statistics: Double, settings: Double) {
        self.statistics = statistics
        self.settings = settings
    }

    /// One number for both: 1 when Statistics covers Habits, 0 on Habits, -1 when Settings covers it.
    public var place: Double { statistics - settings }

    /// Whether both are on the screen, which only happens on the way from one to the other (SP10).
    public var isCrossing: Bool { statistics > 0 && settings > 0 }

    /// The cover while a finger pulls the screens.
    ///
    /// - Parameters:
    ///   - start: The place when the swipe began.
    ///   - moved: How far the finger has moved since, as a share of the width. Right is positive.
    ///   - rest: The place of the selected screen. One swipe goes no further than the screen next to it.
    /// - Returns: The cover, and how far the finger has gone past the last screen.
    public static func pulled(from start: Double, by moved: Double, rest: Double) -> (cover: ScreenCover, past: Double) {
        let wanted = start + moved
        let place = min(max(wanted, max(rest - 1, -1)), min(rest + 1, 1))
        let past = abs(place) == 1 && (wanted - place) * place > 0 ? wanted - place : 0
        return (ScreenCover(statistics: max(place, 0), settings: max(-place, 0)), past)
    }
}
