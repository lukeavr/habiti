import Foundation

/// Decides when scrolling gives a tick (HAP-06): one for every bit of distance, like a wheel with notches. So the
/// faster the list moves, the faster the ticks follow each other.
public struct ScrollTicker: Sendable {
    /// How close together the notches are.
    public struct Pace: Sendable, Equatable {
        /// The distance between two ticks, in points.
        public let spacing: Double
        /// The shortest time between two ticks, in seconds. A fast flick would otherwise become a buzz.
        public let shortestPause: Double

        /// Over habits, weeks, months and years: a little more than a habit row.
        public static let open = Pace(spacing: 72, shortestPause: 0.08)
        /// Over earlier days that are closed: about two ticks for each day (DV-17).
        public static let closedDays = Pace(spacing: 28, shortestPause: 0.04)
    }

    private var notch: Double?
    private var lastTick = -Double.infinity

    public init() {}

    /// A finger starts to scroll. The distance counts from where the list is now.
    public mutating func begin() { notch = nil }

    /// - Parameters:
    ///   - position: How far the list is scrolled, in points.
    ///   - time: The time now, in seconds.
    ///   - pace: How close together the ticks are where the list is now.
    /// - Returns: Whether to give a tick.
    public mutating func move(to position: Double, at time: Double, pace: Pace = .open) -> Bool {
        guard let notch else {
            notch = position
            return false
        }
        // Counting from the last notch, a finger that trembles on the spot gives no ticks.
        let notches = ((position - notch) / pace.spacing).rounded(.towardZero)
        guard notches != 0 else { return false }
        self.notch = notch + notches * pace.spacing
        guard time - lastTick >= pace.shortestPause else { return false }
        lastTick = time
        return true
    }
}
