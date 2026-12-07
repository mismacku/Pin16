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
        "four_wheel_drive": Style(title: "Four-wheel drive", decimals: 0),
        "low_range": Style(title: "Low range", decimals: 0),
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
        // Read only when a recording asks for them (`StandardFields.recordingOnly`).
        "load_abs": Style(title: "Absolute load", decimals: 1),
        "pedal_d": Style(title: "Pedal sensor D", decimals: 1),
        // The same trims as the Toyota block's, read the way a generic scan tool reads
        // them. "Standard" comes first, so a title cut short still tells the two apart.
        "std_long_trim_b1": Style(title: "Standard long trim 1", decimals: 1),
        "std_long_trim_b2": Style(title: "Standard long trim 2", decimals: 1),
        "std_short_trim_b1": Style(title: "Standard short trim 1", decimals: 1),
        "std_short_trim_b2": Style(title: "Standard short trim 2", decimals: 1),
        "evap_purge": Style(title: "EVAP purge", decimals: 1),
        "evap_pressure": Style(title: "EVAP vapor pressure", decimals: 2),
        // Plain counts. The chart menus and chart headings show a title without the
        // Misfires heading, so each says what it counts, and is short enough for one row.
        // A count with no "avg." is this drive's.
        "misfires": Style(title: "Misfires this drive", decimals: 0),
        "misfires_cyl1": Style(title: "Misfires, cyl. 1", decimals: 0),
        "misfires_cyl2": Style(title: "Misfires, cyl. 2", decimals: 0),
        "misfires_cyl3": Style(title: "Misfires, cyl. 3", decimals: 0),
        "misfires_cyl4": Style(title: "Misfires, cyl. 4", decimals: 0),
        "misfires_cyl5": Style(title: "Misfires, cyl. 5", decimals: 0),
        "misfires_cyl6": Style(title: "Misfires, cyl. 6", decimals: 0),
        "misfires_avg": Style(title: "Misfire 10-drive avg.", decimals: 0),
        "misfires_avg_cyl1": Style(title: "Misfire avg., cyl. 1", decimals: 0),
        "misfires_avg_cyl2": Style(title: "Misfire avg., cyl. 2", decimals: 0),
        "misfires_avg_cyl3": Style(title: "Misfire avg., cyl. 3", decimals: 0),
        "misfires_avg_cyl4": Style(title: "Misfire avg., cyl. 4", decimals: 0),
        "misfires_avg_cyl5": Style(title: "Misfire avg., cyl. 5", decimals: 0),
        "misfires_avg_cyl6": Style(title: "Misfire avg., cyl. 6", decimals: 0),
        // The misfire block's working counts: what the monitor has counted since it last
        // took the count, within a few hundred revolutions, so "now".
        "misfire_total": Style(title: "Misfires now", decimals: 0),
        "misfire_cyl1": Style(title: "Misfires now, cyl. 1", decimals: 0),
        "misfire_cyl2": Style(title: "Misfires now, cyl. 2", decimals: 0),
        "misfire_cyl3": Style(title: "Misfires now, cyl. 3", decimals: 0),
        "misfire_cyl4": Style(title: "Misfires now, cyl. 4", decimals: 0),
        "misfire_cyl5": Style(title: "Misfires now, cyl. 5", decimals: 0),
        "misfire_cyl6": Style(title: "Misfires now, cyl. 6", decimals: 0),
        "misfire_firings": Style(title: "Misfire window", decimals: 0),
        // The knock block: a retard below 0, and the learned value it adds to.
        "knock_feedback": Style(title: "Knock feedback", decimals: 1),
        "knock_learned": Style(title: "Knock learned value", decimals: 1),
        "fuel_cut": Style(title: "Decel fuel cut", decimals: 0),
    ]

    static let order: [String] = [
        "speed", "rpm", "coolant", "atf_temp", "gear_bits", "gear_commanded", "lockup",
        "four_wheel_drive", "low_range", "load", "load_abs",
        "throttle", "boost", "mpg", "fuel_rate", "mpg_trip", "power", "torque", "power_wheel",
        "pedal_d", "accel_pedal", "maf", "iat", "advance", "knock_feedback", "knock_learned", "trim_b1", "trim_b2",
        "short_trim_b1", "short_trim_b2", "std_long_trim_b1", "std_long_trim_b2", "std_short_trim_b1", "std_short_trim_b2",
        "afr_b1", "afr_b2", "lambda_b1", "lambda_b2", "o2_voltage", "fuel_cut", "evap_purge", "evap_pressure",
        "cat_temp_1", "cat_temp_2", "battery",
        "baro", "runtime", "cam_target_b1", "cam_advance_b1", "cam_target_b2", "cam_advance_b2",
        "throttle_rel", "throttle_e", "accel_pedal_g", "iat_dup",
        "misfire_total", "misfire_cyl1", "misfire_cyl2", "misfire_cyl3", "misfire_cyl4", "misfire_cyl5", "misfire_cyl6",
        "misfire_firings",
        "misfires", "misfires_cyl1", "misfires_cyl2", "misfires_cyl3", "misfires_cyl4", "misfires_cyl5", "misfires_cyl6",
        "misfires_avg", "misfires_avg_cyl1", "misfires_avg_cyl2", "misfires_avg_cyl3", "misfires_avg_cyl4",
        "misfires_avg_cyl5", "misfires_avg_cyl6",
        "gps_speed", "altitude", "g_long", "g_lat", "pitch", "roll",
    ]

    static func title(for field: Field) -> String {
        styles[field.name]?.title ?? field.name
    }

    /// How full a bar for the value should be, 0 to 1, for the values that have a
    /// natural full scale: the percentages that run 0 to 100, and engine speed. Absolute
    /// load has none: it runs past 100 under boost.
    static func fraction(for field: Field, value: Double) -> Double? {
        switch field.name {
        case "load", "throttle", "throttle_rel", "throttle_e", "pedal_d", "accel_pedal", "accel_pedal_g":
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
        case "lockup", "four_wheel_drive", "low_range", "fuel_cut":
            return (value >= 0.5 ? "On" : "Off", "")
        case "runtime":
            let seconds = Int(value.rounded())
            let clock = "\(seconds / 3600):" + twoDigits((seconds / 60) % 60) + ":" + twoDigits(seconds % 60)
            return (clock, "")
        default:
            let shown = ImperialUnits.convert(value, unit: field.unit)
            let decimals = styles[field.name]?.decimals ?? 1
            let number = shown.value.formatted(.number.precision(.fractionLength(decimals)))
            return (number, unitLabel(for: field))
        }
    }

    /// The unit shown beside the field's values and on its charts: imperial, and none for
    /// a count, which is a bare number.
    static func unitLabel(for field: Field) -> String {
        let unit = ImperialUnits.convert(0, unit: field.unit).unit
        return unit == "count" ? "" : unit
    }
}

/// The Data tab's groups, in the order they are shown.
enum DataGroup: String, CaseIterable, Identifiable {
    case engine
    case fuel
    case transmission
    case temperatures
    case misfires
    case phone
    case other

    var id: String { rawValue }

    /// The heading over the group's values.
    var title: String {
        switch self {
        case .engine: return "Engine"
        case .fuel: return "Fuel"
        case .transmission: return "Transmission"
        case .temperatures: return "Temperatures"
        case .misfires: return "Misfires"
        case .phone: return "Phone"
        case .other: return "Other"
        }
    }

    /// The same in a word, for the filter above the list.
    var short: String {
        switch self {
        case .transmission: return "Trans"
        case .temperatures: return "Temps"
        case .engine, .fuel, .misfires, .phone, .other: return title
        }
    }
}

/// One group's values, as the Data tab lists them.
struct GroupedFields: Identifiable {
    let group: DataGroup
    let fields: [Field]

    var id: DataGroup { group }
}

extension Presentation {

    private static let groups: [DataGroup: Set<String>] = [
        .fuel: [
            "mpg", "fuel_rate", "mpg_trip", "trim_b1", "trim_b2", "short_trim_b1", "short_trim_b2",
            "std_long_trim_b1", "std_long_trim_b2", "std_short_trim_b1", "std_short_trim_b2",
            "afr_b1", "afr_b2", "lambda_b1", "lambda_b2", "o2_voltage", "fuel_cut", "evap_purge", "evap_pressure",
        ],
        .transmission: ["speed", "gear_bits", "gear_commanded", "lockup", "four_wheel_drive", "low_range"],
        .temperatures: ["coolant", "atf_temp", "iat", "iat_dup", "cat_temp_1", "cat_temp_2"],
        .misfires: Set(StandardFields.misfires.map(\.name)).union([
            "misfire_total", "misfire_cyl1", "misfire_cyl2", "misfire_cyl3", "misfire_cyl4", "misfire_cyl5",
            "misfire_cyl6", "misfire_firings",
        ]),
        .phone: ["gps_speed", "altitude", "g_long", "g_lat", "pitch", "roll"],
    ]

    /// The group a value is listed under. What this app has a title for and is in none of
    /// the other groups is the engine's; a value it has never heard of is "Other".
    static func group(for field: Field) -> DataGroup {
        for (group, names) in groups where names.contains(field.name) {
            return group
        }
        return styles[field.name] == nil ? .other : .engine
    }

    /// The fields the Data tab lists: every one but a recording-only field
    /// (`StandardFields.recordingOnly`) that has no value. The link reads those only for a
    /// recording, so they are listed while one reads them or plays back, and a group
    /// left with no fields listed is left out.
    static func listed(_ fields: [Field], values: [String: Double]) -> [Field] {
        fields.filter { !StandardFields.isRecordingOnly($0.name) || values[$0.name] != nil }
    }

    /// The fields a gauge on a page can show, in screen order: every one but the
    /// recording-only fields, whose gauge would be blank unless a recording were reading
    /// them.
    static func gaugeChoices(_ fields: [Field]) -> [Field] {
        ordered(fields).filter { !StandardFields.isRecordingOnly($0.name) }
    }

    /// The fields by group, each group in the usual order, leaving out groups with none.
    static func grouped(_ fields: [Field]) -> [GroupedFields] {
        let inOrder = ordered(fields)
        var out: [GroupedFields] = []
        for group in DataGroup.allCases {
            let members = inOrder.filter { Presentation.group(for: $0) == group }
            if !members.isEmpty {
                out.append(GroupedFields(group: group, fields: members))
            }
        }
        return out
    }
}
