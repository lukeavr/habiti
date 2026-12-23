/// Where Day view settles when scrolling stops close to a date line (DV-16).
public enum DayLines {
    /// How close to a line the list has to stop, in points: about one habit row.
    public static let reach = 60.0

    /// The line to settle on, or nil to stop where the user left the list. Places are measured down the
    /// list, and a place is the one directly under the top bar.
    ///
    /// - Parameters:
    ///   - place: Where the list is about to stop.
    ///   - lines: Where each known day starts.
    ///   - end: The furthest the list can scroll.
    ///   - spareAtEnd: The empty space at the bottom of the list.
    public static func line(near place: Double, lines: [LocalDay: Double], end: Double, spareAtEnd: Double) -> (day: LocalDay, place: Double)? {
        let stop = min(place, end)
        guard let nearest = lines.min(by: { (abs($0.value - stop), $0.key) < (abs($1.value - stop), $1.key) }),
              abs(nearest.value - stop) <= reach, nearest.value <= end else { return nil }
        // At the very end the user wants the last rows. Settling on the line would hide them again.
        if stop >= end - 1 && end - nearest.value > spareAtEnd + 1 { return nil }
        return (nearest.key, nearest.value)
    }
}
