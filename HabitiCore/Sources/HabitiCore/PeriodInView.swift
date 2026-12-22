import Foundation

/// Decides which week, month or year the heading names while the list scrolls (NAV-09).
public enum PeriodInView {
    /// Where one period is on the screen, from top to bottom.
    public struct Place<ID: Hashable & Comparable> {
        public var id: ID
        public var top: Double
        public var bottom: Double

        public init(id: ID, top: Double, bottom: Double) {
            self.id = id
            self.top = top
            self.bottom = bottom
        }
    }

    /// The period that fills most of the space between `top` and `bottom`. If several fill it
    /// equally, it is the latest one, or the earliest when the list is scrolled to its very start.
    ///
    /// - Parameter atStart: The list can scroll and is at its start.
    public static func choose<ID>(_ places: [Place<ID>], top: Double, bottom: Double, atStart: Bool) -> ID? {
        let shown = places.map { (id: $0.id, height: min($0.bottom, bottom) - max($0.top, top)) }.filter { $0.height > 0 }
        guard let most = shown.map(\.height).max() else { return nil }
        // Positions come in fractions of a point, so nearly equal counts as equal.
        let largest = shown.filter { $0.height > most - 1 }.map(\.id)
        return atStart ? largest.min() : largest.max()
    }
}
