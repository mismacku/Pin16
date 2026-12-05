import Foundation

/// How a reading stands against its limits.
public enum GaugeLevel: Int, Comparable, Sendable {
    case normal
    case caution
    case danger

    public static func < (lhs: GaugeLevel, rhs: GaugeLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Where a reading starts to count as high, and as too high, in the units the screen
/// shows (rpm, °F).
public struct GaugeLimit: Equatable, Sendable {
    public let caution: Double
    public let danger: Double

    public init(caution: Double, danger: Double) {
        self.caution = caution
        self.danger = danger
    }

    public func level(_ shown: Double) -> GaugeLevel {
        if shown >= danger { return .danger }
        if shown >= caution { return .caution }
        return .normal
    }
}

/// The limits the Dash colours its readings by. They change how a reading is drawn and
/// nothing else.
///
/// These are the owner's to set. The starting values are for the 2012 Tacoma V6 with the
/// A750F automatic: the tachometer's red zone begins at 5,500 rpm; transmission fluid
/// runs near 165 to 185 °F and up to about 220 °F towing; the coolant figures are common
/// practice, not Toyota's.
public enum GaugeLimits {

    public static let byField: [String: GaugeLimit] = [
        "rpm": GaugeLimit(caution: 5000, danger: 5500),
        "coolant": GaugeLimit(caution: 220, danger: 240),
        "atf_temp": GaugeLimit(caution: 220, danger: 250),
    ]

    /// The level of a reading already in the units the screen shows. A field with no
    /// limits is always normal.
    public static func level(field: String, shown: Double) -> GaugeLevel {
        byField[field]?.level(shown) ?? .normal
    }

    /// The level of a decoded value, which is in the ECU's units.
    public static func level(for field: Field, value: Double) -> GaugeLevel {
        level(field: field.name, shown: ImperialUnits.convert(value, unit: field.unit).value)
    }
}

/// Readings for screenshots that light up what a quiet demo pass leaves dark: high revs,
/// in boost, the converter locked, warm coolant and hot transmission fluid. In the ECU's
/// units, like any decoded pass. The `-sampledrive` launch argument lays them over the
/// demo's values. A real link's readings are never touched.
public enum SampleDrive {

    public static let values: [String: Double] = [
        "rpm": 5300,
        "speed": 113,
        "load": 92,
        "throttle": 81,
        "gear_commanded": 3,
        "gear_bits": 0x10,
        "lockup": 1,
        "coolant": 106,
        "atf_temp": 124,
        "iat": 45,
        // 6.2 psi above atmospheric, in kPa.
        "boost": 42.75,
    ]
}
