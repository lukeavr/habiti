import Foundation

/// How a measured habit is counted: its unit, target, step and partial minimum (spec 4.8, 4.10).
public struct Measure: Sendable, Hashable, Codable {
    /// The unit for an amount of exactly 1, such as "page".
    public var unitSingular: String
    /// The unit for any other amount, such as "pages".
    public var unitPlural: String
    /// The amount that makes an occurrence complete.
    public var target: Double
    /// How much − and + change the total on the log screen (default 1; FP4).
    public var step: Double
    /// The share of the target that makes an occurrence partial, from 0.1 to 0.9 (default 0.5).
    public var partialMinimum: Double

    public init(
        unitSingular: String,
        unitPlural: String,
        target: Double,
        step: Double = 1,
        partialMinimum: Double = 0.5
    ) {
        self.unitSingular = unitSingular
        self.unitPlural = unitPlural
        self.target = Amount.rounded(target)
        self.step = Amount.rounded(step)
        self.partialMinimum = min(max(partialMinimum, 0.1), 0.9)
    }

    /// The unit to show after `amount`: singular for exactly 1, plural otherwise.
    public func unit(for amount: Double) -> String {
        Amount.isEqual(amount, 1) ? unitSingular : unitPlural
    }

    /// The amount a tap adds (DV-15): the habit's own amount, or its step when none is set (SET-05).
    public func tapAmount(_ chosen: Double?) -> Double {
        if let chosen, Amount.rounded(chosen) > 0 { return Amount.rounded(chosen) }
        return step > 0 ? step : 1
    }

    /// How many taps of `amount` complete the habit from nothing.
    public func taps(adding amount: Double) -> Int {
        guard amount > 0 else { return 0 }
        return max(Int((Amount.rounded(target) / amount - 0.0001).rounded(.up)), 1)
    }

    /// The smallest total that counts as partial.
    public var partialThreshold: Double {
        target * partialMinimum
    }
}

/// Whether a habit is simply done or not done, or counts an amount (design section 4.4).
public enum Tracking: Sendable, Hashable, Codable {
    case simple
    case measured(Measure)

    public var measure: Measure? {
        if case .measured(let measure) = self { return measure }
        return nil
    }

    public var isMeasured: Bool { measure != nil }
}

/// Amounts and targets allow one decimal place, so "1.5 litres" works (FP4).
public enum Amount {
    /// Rounds to one decimal place.
    public static func rounded(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }

    /// Compares two amounts at one decimal place, so sums such as 0.1 + 0.2 behave.
    public static func isEqual(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) < 0.05
    }

    /// Whether `a` is at least `b`, at one decimal place.
    public static func isAtLeast(_ a: Double, _ b: Double) -> Bool {
        a > b - 0.05
    }

    /// Shows an amount without ".0" when it is whole: 12, 1.5 (FP4). Uses "." as the separator;
    /// the app formats amounts for display with the device's locale instead.
    public static func plainText(_ value: Double) -> String {
        let r = rounded(value)
        if r == r.rounded() {
            return String(Int(r))
        }
        let tenths = Int((abs(r) * 10).rounded())
        return (r < 0 ? "-" : "") + "\(tenths / 10).\(tenths % 10)"
    }
}

/// What a tap on a habit row does (design section 4.3, spec 4.4).
public enum TapBehaviour: String, Sendable, Hashable, Codable, CaseIterable {
    /// Simple habits: mark done, or undo. Measured habits: open the log screen.
    case smart
    /// Simple habits: as smart. Measured habits: log the amount still needed (OUT-03).
    case alwaysComplete
    /// Simple habits: as smart. Measured habits: add the habit's own amount, such as 1 minute
    /// (DV-15). Chosen per habit only, because units differ between habits (SET-05).
    case addAmount
}

/// What a swipe right on a habit row does (spec 4.4).
public enum SwipeBehaviour: String, Sendable, Hashable, Codable, CaseIterable {
    /// Simple habits: as a tap. Measured habits: log the amount still needed.
    case complete
    /// Open the log screen.
    case openLog
}
