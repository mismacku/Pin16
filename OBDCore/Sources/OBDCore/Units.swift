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

/// The shift lever's position from the `gear_bits` field. This is where the lever sits
/// (P R N D 4 3 2 L), not the gear the transmission is in.
///
/// P, R, N and D each have a bit of their own in the high half of the byte. The three
/// lowest positions leave the high half empty and use the low half, as read on the truck
/// on 2026-12-05 with the key on and the engine off: 3 = 0x04, 2 = 0x02, L = 0x03.
///
/// Bit 0x08 has only been seen together with D, and what it marks is not settled, so D
/// with it still reads D. Any other value is shown raw rather than guessed at.
public enum ShiftRange {

    public static func label(bits: Int) -> String {
        if bits & 0x80 != 0 { return "P" }
        if bits & 0x40 != 0 { return "R" }
        if bits & 0x20 != 0 { return "N" }
        if bits & 0x10 != 0 { return "D" }
        switch bits {
        case 0x04: return "3"
        case 0x02: return "2"
        case 0x03: return "L"
        default: return "0x" + String(bits, radix: 16, uppercase: true)
        }
    }
}
