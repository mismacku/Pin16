import Foundation

// What the Lock Screen and the Dynamic Island show while a recording is under way, worked
// out here from the model's values so that the widget extension only draws it. Everything
// is already in words and imperial units: the extension knows nothing of fields, rules or
// conversions.

/// One temperature as the Lock Screen shows it: a short title over a whole number of
/// degrees Fahrenheit, and how it stands against its limits.
public struct LockScreenReading: Codable, Hashable, Sendable, Identifiable {
    /// The field it comes from. Used to tell the readings apart, never shown.
    public let field: String
    /// A short title that fits over a number: "Coolant", "Trans", "Intake".
    public let title: String
    /// The whole number of degrees, or a dash when there is no reading.
    public let value: String
    /// "°F".
    public let unit: String
    /// How the reading stands against its limits; normal when there is no reading.
    public let level: GaugeLevel

    public var id: String { field }

    /// Whether there is a reading at all.
    public var hasReading: Bool {
        value != LockScreenStatus.noReading
    }

    /// What VoiceOver says, e.g. "Trans 231 °F, warm".
    public var spoken: String {
        guard hasReading else { return "\(title), no reading" }
        let reading = "\(title) \(value) \(unit)"
        return level == .normal ? reading : "\(reading), \(AlarmWords.state(level: level, unit: unit))"
    }

    public init(field: String, title: String, value: String, unit: String, level: GaugeLevel) {
        self.field = field
        self.title = title
        self.value = value
        self.unit = unit
        self.level = level
    }

    // `GaugeLevel` is not `Codable` itself, so its raw value is written here.
    private enum CodingKeys: String, CodingKey {
        case field, title, value, unit, level
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        field = try container.decode(String.self, forKey: .field)
        title = try container.decode(String.self, forKey: .title)
        value = try container.decode(String.self, forKey: .value)
        unit = try container.decode(String.self, forKey: .unit)
        let raw = try container.decode(Int.self, forKey: .level)
        level = GaugeLevel(rawValue: raw) ?? .normal
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(field, forKey: .field)
        try container.encode(title, forKey: .title)
        try container.encode(value, forKey: .value)
        try container.encode(unit, forKey: .unit)
        try container.encode(level.rawValue, forKey: .level)
    }
}

/// Everything the Lock Screen and the Dynamic Island show of a recording that changes
/// while it runs: the three temperatures, the number of marks, and the alarm on show. The
/// recording's name and start, which do not change, travel separately.
///
/// It is sent to the system with every update of the Live Activity, which allows at most
/// 4 KB for it and the fixed part together; this is a few hundred bytes.
public struct LockScreenStatus: Codable, Hashable, Sendable {

    /// Coolant, transmission fluid and intake air, in that order.
    public var readings: [LockScreenReading]
    /// Moments marked so far in the recording.
    public var marks: Int
    /// The alarm on show, in the banner's words ("Transmission fluid 255 °F"), or nil.
    public var alarm: String?

    public init(readings: [LockScreenReading], marks: Int, alarm: String?) {
        self.readings = readings
        self.marks = marks
        self.alarm = alarm
    }

    /// What stands in for a number when there is no reading.
    public static let noReading = "—"

    /// The temperatures shown, by field, with their short titles.
    public static let shown: [(field: String, title: String)] = [
        ("coolant", "Coolant"),
        ("atf_temp", "Trans"),
        ("iat", "Intake"),
    ]

    /// The field shown beside the Dynamic Island's camera when there is room for one
    /// figure only: transmission fluid, the one that climbs on a long pull or a tow.
    public static let compactField = "atf_temp"

    /// Works out what the Lock Screen shows.
    /// - Parameters:
    ///   - values: the model's latest decoded values, in the rules file's (metric) units.
    ///   - fields: the model's fields, for each value's unit.
    ///   - limits: the limits in use, by field (`GaugeLimits.byField`). A field without an
    ///     entry is always normal.
    ///   - marks: the recording's marks so far.
    ///   - alarm: the alarm banner's text, if one is up.
    public static func make(
        values: [String: Double],
        fields: [Field],
        limits: [String: GaugeLimit],
        marks: Int,
        alarm: String?
    ) -> LockScreenStatus {
        let readings = shown.map { item -> LockScreenReading in
            let unit = fields.first { $0.name == item.field }?.unit
            guard let value = values[item.field], value.isFinite, unit != nil else {
                return LockScreenReading(field: item.field, title: item.title, value: noReading, unit: "°F", level: .normal)
            }
            let display = ImperialUnits.convert(value, unit: unit)
            let level = limits[item.field]?.level(display.value) ?? .normal
            return LockScreenReading(
                field: item.field,
                title: item.title,
                value: String(Int(display.value.rounded())),
                unit: display.unit,
                level: level
            )
        }
        let text = alarm?.trimmingCharacters(in: .whitespacesAndNewlines)
        return LockScreenStatus(readings: readings, marks: max(marks, 0), alarm: (text?.isEmpty ?? true) ? nil : text)
    }

    /// Before any value has arrived: dashes, no marks, no alarm.
    public static let empty = make(values: [:], fields: [], limits: [:], marks: 0, alarm: nil)

    /// The reading from `field`, if it is one of those shown.
    public func reading(_ field: String) -> LockScreenReading? {
        readings.first { $0.field == field }
    }

    /// The reading shown when there is room for one figure only.
    public var compact: LockScreenReading? {
        reading(Self.compactField)
    }

    /// The highest level among the readings.
    public var worstLevel: GaugeLevel {
        readings.map(\.level).max() ?? .normal
    }
}
