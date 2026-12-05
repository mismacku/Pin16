import Foundation
import OBDCore

/// How each field is shown: its title, decimal places and place on the Data tab. A field
/// the rules file gains later shows up without an entry here, under its own name, after
/// the listed ones.
enum Presentation {

    struct Style {
        let title: String
        let decimals: Int
    }

    static let styles: [String: Style] = [
        "speed": Style(title: "Speed", decimals: 0),
        // Worked out on the phone from what is read: estimates, and titled as such.
        "mpg": Style(title: "Fuel economy (est.)", decimals: 1),
        "fuel_rate": Style(title: "Fuel flow (est.)", decimals: 2),
        "mpg_trip": Style(title: "Trip average (est.)", decimals: 1),
        "power": Style(title: "Engine power (est.)", decimals: 0),
        "torque": Style(title: "Engine torque (est.)", decimals: 0),
        "power_wheel": Style(title: "Wheel power (est.)", decimals: 0),
        // From the phone's own sensors.
        "gps_speed": Style(title: "GPS speed", decimals: 0),
        "altitude": Style(title: "Altitude (GPS)", decimals: 0),
        "g_long": Style(title: "Longitudinal g", decimals: 2),
        "g_lat": Style(title: "Lateral g", decimals: 2),
        "pitch": Style(title: "Pitch", decimals: 1),
        "roll": Style(title: "Roll", decimals: 1),
        "rpm": Style(title: "Engine speed", decimals: 0),
        "coolant": Style(title: "Coolant", decimals: 0),
        "atf_temp": Style(title: "Transmission fluid", decimals: 0),
        "gear_bits": Style(title: "Shift range", decimals: 0),
        "gear_commanded": Style(title: "Commanded gear", decimals: 0),
        "lockup": Style(title: "Lock-up", decimals: 0),
        "load": Style(title: "Calculated load", decimals: 0),
        "throttle": Style(title: "Throttle", decimals: 1),
        "boost": Style(title: "Boost (estimated)", decimals: 1),
        "throttle_rel": Style(title: "Relative throttle", decimals: 1),
        "throttle_e": Style(title: "Throttle sensor E", decimals: 1),
        "accel_pedal": Style(title: "Pedal sensor F", decimals: 1),
        "accel_pedal_g": Style(title: "Pedal sensor G", decimals: 1),
        "maf": Style(title: "Mass airflow", decimals: 2),
        "iat": Style(title: "Intake air", decimals: 0),
        "iat_dup": Style(title: "Stored intake temp", decimals: 0),
        "advance": Style(title: "Ignition advance", decimals: 1),
        "trim_b1": Style(title: "Long trim, bank 1", decimals: 1),
        "trim_b2": Style(title: "Long trim, bank 2", decimals: 1),
        "short_trim_b1": Style(title: "Short trim, bank 1", decimals: 1),
        "short_trim_b2": Style(title: "Short trim, bank 2", decimals: 1),
        "afr_b1": Style(title: "Air-fuel ratio, bank 1", decimals: 2),
        "afr_b2": Style(title: "Air-fuel ratio, bank 2", decimals: 2),
        "lambda_b1": Style(title: "Lambda, bank 1", decimals: 3),
        "lambda_b2": Style(title: "Lambda, bank 2", decimals: 3),
        "o2_voltage": Style(title: "O2 sensor", decimals: 3),
        "cat_temp_1": Style(title: "Catalyst 1", decimals: 0),
        "cat_temp_2": Style(title: "Catalyst 2", decimals: 0),
        "battery": Style(title: "Battery", decimals: 2),
        "baro": Style(title: "Barometer", decimals: 1),
        "runtime": Style(title: "Run time", decimals: 0),
        "cam_target_b1": Style(title: "Cam target, bank 1", decimals: 1),
        "cam_advance_b1": Style(title: "Cam advance, bank 1", decimals: 1),
        "cam_target_b2": Style(title: "Cam target, bank 2", decimals: 1),
        "cam_advance_b2": Style(title: "Cam advance, bank 2", decimals: 1),
    ]

    static let order: [String] = [
        "speed", "rpm", "coolant", "atf_temp", "gear_bits", "gear_commanded", "lockup", "load",
        "throttle", "boost", "mpg", "fuel_rate", "mpg_trip", "power", "torque", "power_wheel",
        "accel_pedal", "maf", "iat", "advance", "trim_b1", "trim_b2",
        "short_trim_b1", "short_trim_b2", "afr_b1", "afr_b2", "lambda_b1", "lambda_b2", "o2_voltage", "cat_temp_1", "cat_temp_2", "battery",
        "baro", "runtime", "cam_target_b1", "cam_advance_b1", "cam_target_b2", "cam_advance_b2",
        "throttle_rel", "throttle_e", "accel_pedal_g", "iat_dup",
        "gps_speed", "altitude", "g_long", "g_lat", "pitch", "roll",
    ]

    static func title(for field: Field) -> String {
        styles[field.name]?.title ?? field.name
    }

    /// How full a bar for the value should be, 0 to 1, for the values that have a
    /// natural full scale: the percentages that run 0 to 100, and engine speed.
    static func fraction(for field: Field, value: Double) -> Double? {
        switch field.name {
        case "load", "throttle", "throttle_rel", "throttle_e", "accel_pedal", "accel_pedal_g":
            return min(max(value / 100, 0), 1)
        case "rpm":
            return min(max(value / 6000, 0), 1)
        default:
            return nil
        }
    }

    static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    /// The fields in screen order: the listed ones first, then any others as the rules
    /// file has them.
    static func ordered(_ fields: [Field]) -> [Field] {
        var rank: [String: Int] = [:]
        for (index, name) in order.enumerated() {
            rank[name] = index
        }
        let listed = fields
            .filter { rank[$0.name] != nil }
            .sorted { (rank[$0.name] ?? 0) < (rank[$1.name] ?? 0) }
        let unlisted = fields.filter { rank[$0.name] == nil }
        return listed + unlisted
    }

    /// The value as the screen shows it. Temperatures, speed and airflow are converted to
    /// imperial; the rules file itself stays in the ECU's units.
    static func text(for field: Field, value: Double) -> (value: String, unit: String) {
        switch field.name {
        case "gear_bits":
            return (ShiftRange.label(bits: Int(value.rounded())), "")
        case "gear_commanded":
            return (String(Int(value.rounded())), "")
        case "lockup":
            return (value >= 0.5 ? "On" : "Off", "")
        case "runtime":
            let seconds = Int(value.rounded())
            let clock = "\(seconds / 3600):" + twoDigits((seconds / 60) % 60) + ":" + twoDigits(seconds % 60)
            return (clock, "")
        default:
            let shown = ImperialUnits.convert(value, unit: field.unit)
            let decimals = styles[field.name]?.decimals ?? 1
            let number = shown.value.formatted(.number.precision(.fractionLength(decimals)))
            return (number, shown.unit)
        }
    }
}
