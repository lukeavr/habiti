import Foundation

/// The movement of a screen after the finger lifts (NAV-15): it carries on at the speed it had, slows down
/// and stops at its place without going past it.
///
/// It is a critically damped spring. A flick that would carry the screen past its place makes the spring
/// stiffer, so a fast swipe arrives sooner instead of bouncing.
public struct Glide: Sendable, Hashable {
    public let target: Double
    private let distance: Double
    private let velocity: Double
    private let stiffness: Double

    /// From rest, a screen covers 99% of its way in about 0.35 seconds.
    private static let restStiffness = 19.0
    /// Closer than this counts as arrived: about a fifth of a point on an iPhone.
    private static let tolerance = 0.0005

    /// - Parameters:
    ///   - velocity: How fast the value changes when the finger lifts, in units a second.
    public init(from start: Double, to target: Double, velocity: Double = 0) {
        self.target = target
        distance = start - target
        self.velocity = velocity
        let isTowards = velocity * distance < 0
        stiffness = isTowards ? max(Self.restStiffness, abs(velocity / distance)) : Self.restStiffness
    }

    /// Where the screen is, `time` seconds after the finger lifted.
    public func value(at time: Double) -> Double {
        let time = max(time, 0)
        return target + (distance + (velocity + stiffness * distance) * time) * exp(-stiffness * time)
    }

    public func isDone(at time: Double) -> Bool {
        // A screen that is moving away can pass close to its place on the way out.
        time * stiffness > 1 && abs(value(at: time) - target) < Self.tolerance || distance == 0 && velocity == 0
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
