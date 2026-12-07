import Foundation

/// A summary's numbers as text, so the recording's page in the app and the report page
/// word them the same way.
public enum DriveSummaryFormat {

    /// What is shown for a value the recording could not give.
    public static let none = DriveFormat.none

    /// "14.6 mi".
    public static func miles(_ miles: Double?) -> String {
        DriveFormat.value(miles, decimals: 1, unit: "mi")
    }

    /// "15.1 mpg".
    public static func mpg(_ mpg: Double?) -> String {
        DriveFormat.value(mpg, decimals: 1, unit: "mpg")
    }

    /// "0.97 gal".
    public static func gallons(_ gallons: Double?) -> String {
        DriveFormat.value(gallons, decimals: 2, unit: "gal")
    }

    /// "68 mph".
    public static func mph(_ mph: Double?) -> String {
        DriveFormat.value(mph, decimals: 0, unit: "mph")
    }

    /// A length of time as "0:42", "30:38" or "1:02:03", or `none`.
    public static func duration(_ seconds: Double?) -> String {
        guard let seconds = seconds, seconds.isFinite else { return none }
        return DriveFormat.clock(seconds)
    }

    /// A moment in the recording, as the time into it: "12:22".
    public static func moment(_ seconds: Double) -> String {
        DriveFormat.clock(seconds)
    }

    /// A value in its unit, with the decimals that unit is read to: "5,180 rpm",
    /// "196 °F", "6.8 psi", "14.3 V".
    public static func value(_ value: Double, unit: String) -> String {
        guard value.isFinite else { return none }
        switch unit {
        case "rpm":
            return grouped(value) + " rpm"
        case "psi", "V", "inHg":
            return String(format: "%.1f", value) + " " + unit
        case "%":
            return String(format: "%.1f", value) + "%"
        case "°":
            return String(format: "%.1f", value) + "°"
        default:
            return String(format: "%.0f", value) + " " + unit
        }
    }

    /// A trim or another signed share: "+2.3%", "-4.7%" or "0.0%".
    public static func percent(_ percent: Double) -> String {
        TrimMap.text(percent: percent)
    }

    /// One length of time as a share of another: "17%". `none` when the whole is zero.
    public static func share(_ part: Double?, of whole: Double) -> String {
        guard let part = part, whole > 0, part.isFinite else { return none }
        return String(format: "%.0f", part / whole * 100) + "%"
    }

    /// How the truck's speed stands against GPS: "reads 5% low", "reads 2% high" or
    /// "matches GPS". `none` when the summary has no ratio.
    public static func speedCheck(_ ratio: Double?) -> String {
        guard let ratio = ratio, ratio.isFinite, ratio > 0 else { return none }
        let percent = ((ratio - 1) * 100).rounded()
        if percent == 0 {
            return "matches GPS"
        }
        return "reads \(Int(abs(percent)))% " + (percent < 0 ? "low" : "high")
    }

    /// Where a bit is, for someone looking it up: "2125 byte 6 bit 0x20".
    public static func place(of bit: DriveSummary.SwitchBit) -> String {
        bit.block + " byte \(bit.byte) bit " + String(format: "0x%02X", bit.mask)
    }

    /// A trim's place on the map in words, "1,500–2,000 rpm, 20–30% load", or "whole
    /// drive" for an average over all of it.
    public static func place(of trim: DriveSummary.Trim) -> String {
        guard let rpm = trim.rpm, let load = trim.load else { return "whole drive" }
        return rpm + ", " + load
    }

    /// Items as they are said in a sentence: "1", "1 and 3", "1, 3, 4 and 5".
    public static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        guard items.count > 1 else { return last }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }

    /// A count, or the middle of several, as a number: "3", or "2.5" between two.
    public static func count(_ value: Double) -> String {
        guard value.isFinite else { return none }
        return value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    /// A whole number with a comma at each thousand: "5,180".
    public static func grouped(_ value: Double) -> String {
        let whole = Int(value.rounded())
        let digits = String(abs(whole))
        var out = ""
        for (offset, digit) in digits.enumerated() {
            if offset > 0 && (digits.count - offset) % 3 == 0 {
                out.append(",")
            }
            out.append(digit)
        }
        return (whole < 0 ? "-" : "") + out
    }
}
