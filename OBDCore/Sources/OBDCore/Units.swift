import Foundation

/// A value ready for the screen.
public struct DisplayValue: Equatable, Sendable {
    public let value: Double
    public let unit: String

    public init(value: Double, unit: String) {
        self.value = value
        self.unit = unit
    }
}

/// The rules file keeps the ECU's own (metric) units, so it stays a straight copy of the
/// source. The screen shows imperial; this is the only place the two meet.
public enum ImperialUnits {

    public static func convert(_ value: Double, unit: String?) -> DisplayValue {
        switch unit ?? "" {
        case "C":
            return DisplayValue(value: value * 9 / 5 + 32, unit: "°F")
        case "km/h":
            return DisplayValue(value: value * 0.621371192, unit: "mph")
        case "g/s":
            return DisplayValue(value: value * 0.132277357, unit: "lb/min")
        case "deg":
            return DisplayValue(value: value, unit: "°")
        case "kPa":
            return DisplayValue(value: value * 0.295299831, unit: "inHg")
        case "kPa gauge":
            // Pressure above (or, negative, below) barometric: boost and vacuum.
            return DisplayValue(value: value * 0.145037738, unit: "psi")
        case let other:
            return DisplayValue(value: value, unit: other)
        }
    }
}

/// The shift lever's range from the `gear_bits` field: one bit per position.
/// This is the lever position, not the engaged gear.
public enum ShiftRange {

    public static func label(bits: Int) -> String {
        if bits & 0x80 != 0 { return "P" }
        if bits & 0x40 != 0 { return "R" }
        if bits & 0x20 != 0 { return "N" }
        if bits & 0x10 != 0 { return "D" }
        return "0x" + String(bits, radix: 16, uppercase: true)
    }
}
