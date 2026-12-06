import Foundation

/// The tach's scale: zero to `fullScale`, with its upper zones where the engine speed
/// limits put them.
public enum TachScale {

    /// The top of the scale, in rpm. A scale, not a red line.
    public static let fullScale = 6000.0

    /// An engine speed as a share of the scale, 0 to 1.
    public static func fraction(rpm: Double) -> Double {
        guard rpm.isFinite else { return 0 }
        return min(max(rpm / fullScale, 0), 1)
    }

    /// Where the caution and danger zones begin, as shares of the scale. Nil when the
    /// engine speed has no limits (the owner switched them off).
    public static func zones(limit: GaugeLimit?) -> (caution: Double, danger: Double)? {
        guard let limit = limit else { return nil }
        let danger = fraction(rpm: limit.danger)
        let caution = min(fraction(rpm: limit.caution), danger)
        return (caution, danger)
    }
}

/// The short bar under a temperature: most of it is the normal range, and its last two
/// stretches are the caution and danger zones, so a glance shows how far a reading is
/// from its limits.
public enum RangeScale {

    /// The share of the bar that each of the two upper zones takes.
    public static let zoneShare = 0.14

    /// The readings at the two ends of the bar for `limit`. The danger zone is drawn as
    /// wide as the caution zone, and the scale below is stretched to fit the rest.
    public static func bounds(for limit: GaugeLimit) -> (low: Double, high: Double) {
        let zone = limit.danger - limit.caution
        guard zone > 0, zone.isFinite else {
            // Limits that are not in order give no scale to draw on.
            return (limit.caution, limit.caution)
        }
        let high = limit.danger + zone
        return (high - zone / zoneShare, high)
    }

    /// Where `shown` sits along the bar, 0 to 1. The caution limit is at 0.72 and the
    /// danger limit at 0.86, whatever their values.
    public static func position(shown: Double, limit: GaugeLimit) -> Double {
        let ends = bounds(for: limit)
        guard ends.high > ends.low, shown.isFinite else { return 0 }
        return min(max((shown - ends.low) / (ends.high - ends.low), 0), 1)
    }
}
