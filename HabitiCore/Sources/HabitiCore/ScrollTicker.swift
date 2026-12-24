import Foundation

/// Decides when scrolling gives a tick (HAP-06): one for every bit of distance, like a wheel with notches.
public struct ScrollTicker: Sendable {
    /// The distance between two ticks, in points: a little less than a habit row.
    public static let spacing = 40.0
    /// The shortest time between two ticks. A fast flick would otherwise become a buzz.
    public static let shortestPause = 0.045

    private var notch: Double?
    private var lastTick = -Double.infinity

    public init() {}

    /// A finger starts to scroll. The distance counts from where the list is now.
    public mutating func begin() { notch = nil }

    /// - Parameters:
    ///   - position: How far the list is scrolled, in points.
    ///   - time: The time now, in seconds.
    /// - Returns: Whether to give a tick.
    public mutating func move(to position: Double, at time: Double) -> Bool {
        guard let notch else {
            notch = position
            return false
        }
        // Counting from the last notch, a finger that trembles on the spot gives no ticks.
        let notches = ((position - notch) / Self.spacing).rounded(.towardZero)
        guard notches != 0 else { return false }
        self.notch = notch + notches * Self.spacing
        guard time - lastTick >= Self.shortestPause else { return false }
        lastTick = time
        return true
    }
}
