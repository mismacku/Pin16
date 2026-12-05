import Foundation

/// A reading that has gone high enough to tell the driver about.
public struct AlarmEvent: Equatable, Sendable {
    public let field: String
    public let level: GaugeLevel
    /// The reading in the units the screen shows.
    public let shown: Double
    public let time: Date
    /// A danger that is still going on, raised again as a reminder.
    public let isReminder: Bool

    public init(field: String, level: GaugeLevel, shown: Double, time: Date, isReminder: Bool) {
        self.field = field
        self.level = level
        self.shown = shown
        self.time = time
        self.isReminder = isReminder
    }
}

/// Decides when a reading's limits should raise an alarm.
///
/// Fed every reading that has limits, it raises one when a reading goes into caution or
/// danger, again when it rises from caution to danger, and again every `reminderInterval`
/// while it stays in danger. Falling back says nothing. A reading that hovers at a limit
/// does not chatter: once raised, a level is only ready to be raised again after the
/// reading has fallen below that limit by a quarter of the gap between caution and
/// danger (125 rpm, 5 °F for coolant). With no link it raises nothing, and losing the
/// link forgets everything, so the next drive starts afresh.
public struct AlarmWatch: Sendable {

    /// How often a danger that goes on is raised again.
    public static let reminderInterval: TimeInterval = 30

    /// Whether the truck (or a recording) is feeding readings. Setting it false forgets
    /// every reading's state.
    public var isConnected: Bool {
        didSet {
            if !isConnected {
                states = [:]
            }
        }
    }

    private struct State: Sendable {
        /// The highest level raised and not yet left by the margin.
        var raised: GaugeLevel
        /// When `raised` was last raised or repeated.
        var at: Date
    }

    private var states: [String: State] = [:]

    public init(isConnected: Bool = false) {
        self.isConnected = isConnected
    }

    /// How far below a limit a reading must fall before that level can be raised again.
    public static func margin(for limit: GaugeLimit) -> Double {
        (limit.danger - limit.caution) / 4
    }

    /// Takes in one reading, in the units the screen shows, against its limits. Returns
    /// the alarm to raise, if there is one.
    public mutating func observe(field: String, shown: Double, limit: GaugeLimit, at time: Date) -> AlarmEvent? {
        guard isConnected, shown.isFinite else { return nil }
        let level = limit.level(shown)
        var state = states[field] ?? State(raised: .normal, at: time)

        // A raised level is ready again once the reading is below it by the margin.
        let settled = limit.level(shown + Self.margin(for: limit))
        if settled < state.raised {
            state.raised = settled
        }

        var event: AlarmEvent?
        if level > state.raised {
            state.raised = level
            state.at = time
            event = AlarmEvent(field: field, level: level, shown: shown, time: time, isReminder: false)
        } else if level == .danger, time.timeIntervalSince(state.at) >= Self.reminderInterval {
            state.at = time
            event = AlarmEvent(field: field, level: level, shown: shown, time: time, isReminder: true)
        }
        states[field] = state
        return event
    }

    /// Forgets a reading, as when its limits are switched off.
    public mutating func forget(field: String) {
        states[field] = nil
    }
}

/// The words an alarm is shown and spoken with.
public enum AlarmWords {

    /// What is wrong, in a word: temperatures are warm or hot, everything else high or
    /// too high.
    public static func state(level: GaugeLevel, unit: String) -> String {
        let isTemperature = unit.hasPrefix("°")
        switch level {
        case .normal:
            return "normal"
        case .caution:
            return isTemperature ? "warm" : "high"
        case .danger:
            return isTemperature ? "hot" : "too high"
        }
    }

    /// The banner's line, e.g. "Transmission fluid 255 °F".
    public static func banner(title: String, value: String, unit: String) -> String {
        unit.isEmpty ? "\(title) \(value)" : "\(title) \(value) \(unit)"
    }

    /// What the phone says, e.g. "Transmission fluid hot. 255 degrees."
    public static func spoken(title: String, level: GaugeLevel, value: String, unit: String) -> String {
        let said = spokenUnit(unit)
        let reading = said.isEmpty ? value : "\(value) \(said)"
        return "\(title) \(state(level: level, unit: unit)). \(reading)."
    }

    /// A unit as it should be read out; speech makes poor work of the symbols.
    static func spokenUnit(_ unit: String) -> String {
        switch unit {
        case "°F", "°C", "°":
            return "degrees"
        case "rpm":
            return "R P M"
        case "psi":
            return "P S I"
        default:
            return unit
        }
    }
}

/// Turns what the owner types into a limit or a setting, and back.
public enum NumberEntry {

    /// The number in `text`, or nil if it is not one. A comma is taken as the decimal
    /// point, as keypads in some regions type it.
    public static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// A number as the entry field starts out: no trailing zeros, no grouping.
    public static func text(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(value)
    }

    /// Why a caution and danger pair as typed cannot be used, or nil if it can.
    public static func limitProblem(caution: String, danger: String) -> String? {
        guard let low = parse(caution), let high = parse(danger) else {
            return "Enter a number for each."
        }
        if low >= high {
            return "Caution must be below danger."
        }
        return nil
    }
}
