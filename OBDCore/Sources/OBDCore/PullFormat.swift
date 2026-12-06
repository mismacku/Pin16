import Foundation

/// A pull report's values as the screen shows them: imperial, with their units, and a
/// dash for a value the recording did not have.
public enum PullFormat {

    /// What a value is, which says how it is converted and written.
    public enum Kind: Sendable {
        case seconds
        /// Road speed, from km/h.
        case speed
        case rpm
        /// Estimated boost, from kPa above barometric.
        case boost
        case horsepower
        case torque
        case degrees
        /// A fuel trim, percent.
        case trim
        case volts
        /// A temperature, from °C.
        case temperature
        /// A change of temperature, from °C.
        case temperatureChange
        case rowsPerSecond
        case count

        /// The value in the unit shown.
        public func imperial(_ value: Double) -> Double {
            switch self {
            case .speed: return value * 0.621371192
            case .boost: return value * 0.145037738
            case .temperature: return value * 9 / 5 + 32
            case .temperatureChange: return value * 9 / 5
            default: return value
            }
        }

        var unit: String {
            switch self {
            case .seconds: return "s"
            case .speed: return "mph"
            case .rpm: return "rpm"
            case .boost: return "psi"
            case .horsepower: return "hp"
            case .torque: return "lb-ft"
            case .degrees: return "°"
            case .trim: return "%"
            case .volts: return "V"
            case .temperature, .temperatureChange: return "°F"
            case .rowsPerSecond, .count: return ""
            }
        }

        var decimals: Int {
            switch self {
            case .seconds, .boost, .degrees, .trim, .rowsPerSecond: return 1
            case .volts: return 2
            default: return 0
            }
        }

        /// Signed values show their sign, as boost against vacuum and trims do.
        var alwaysSigned: Bool {
            switch self {
            case .boost, .trim, .temperatureChange: return true
            default: return false
            }
        }
    }

    /// A value in its unit, "83 mph", "+7.1 psi", "5,400 rpm", or a dash.
    public static func text(_ value: Double?, _ kind: Kind) -> String {
        guard let value = value, value.isFinite else { return DriveFormat.none }
        return number(kind.imperial(value), kind, signed: kind.alwaysSigned)
    }

    /// B less A in the unit shown, always signed: "+4 °F", "-0.5 psi". A dash when either
    /// is missing.
    public static func difference(_ a: Double?, _ b: Double?, _ kind: Kind) -> String {
        guard let a = a, let b = b, a.isFinite, b.isFinite else { return DriveFormat.none }
        return number(kind.imperial(b) - kind.imperial(a), kind, signed: true)
    }

    /// A range as "18.0 to 22.5°", or a dash.
    public static func range(_ range: PullRange?, _ kind: Kind) -> String {
        guard let range = range else { return DriveFormat.none }
        let low = number(kind.imperial(range.lowest), kind, signed: kind.alwaysSigned, withUnit: false)
        return low + " to " + text(range.highest, kind)
    }

    /// The line a list shows for a pull: "45 to 83 mph · 8.6 s · peak +7.1 psi".
    public static func headline(_ report: PullReport) -> String {
        var parts: [String] = []
        if let start = report.speedStart, let end = report.speedEnd {
            parts.append(number(Kind.speed.imperial(start), .speed, signed: false, withUnit: false)
                + " to " + text(end, .speed))
        }
        parts.append(text(report.duration, .seconds))
        if report.peakBoost != nil {
            parts.append("peak " + text(report.peakBoost, .boost))
        }
        return parts.joined(separator: " · ")
    }

    /// An upshift as "2 to 3" or, found from engine speed alone, "Shift 1".
    public static func shiftTitle(_ shift: PullShift, number: Int) -> String {
        if let from = shift.fromGear, let to = shift.toGear {
            return "\(from) to \(to)"
        }
        return "Shift \(number)"
    }

    /// The pull's start within its recording, "at 0:08".
    public static func startText(_ report: PullReport) -> String {
        "at " + DriveFormat.clock(report.start)
    }

    static func number(_ value: Double, _ kind: Kind, signed: Bool, withUnit: Bool = true) -> String {
        let decimals = kind.decimals
        var body: String
        if kind == .rpm || kind == .count {
            body = grouped(Int(abs(value).rounded()))
        } else {
            body = String(format: "%.\(decimals)f", abs(value))
        }
        // Rounded to nothing, a value has no sign.
        let isZero = Double(body.replacingOccurrences(of: ",", with: "")) == 0
        if value < 0 && !isZero {
            body = "-" + body
        } else if signed && !isZero {
            body = "+" + body
        }
        guard withUnit, !kind.unit.isEmpty else { return body }
        return kind.unit == "°" ? body + "°" : body + " " + kind.unit
    }

    /// A whole number with commas between thousands: "5,400".
    static func grouped(_ value: Int) -> String {
        let digits = String(value)
        var out = ""
        for (index, character) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                out.append(",")
            }
            out.append(character)
        }
        return out
    }
}

/// Two pulls side by side: the same lines for both, with B less A.
public enum PullComparison {

    /// One line of the table, ready to show.
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let a: String
        public let b: String
        public let difference: String

        public init(id: String, title: String, a: String, b: String, difference: String) {
            self.id = id
            self.title = title
            self.a = a
            self.b = b
            self.difference = difference
        }
    }

    /// The table for pull A against pull B.
    public static func rows(_ a: PullReport, _ b: PullReport) -> [Row] {
        var rows: [Row] = []

        func line(_ id: String, _ title: String, _ kind: PullFormat.Kind, _ value: (PullReport) -> Double?) {
            let first = value(a)
            let second = value(b)
            rows.append(Row(
                id: id,
                title: title,
                a: PullFormat.text(first, kind),
                b: PullFormat.text(second, kind),
                difference: PullFormat.difference(first, second, kind)
            ))
        }

        line("duration", "Length", .seconds) { $0.duration }
        line("speedStart", "Speed at start", .speed) { $0.speedStart }
        line("speedEnd", "Speed at end", .speed) { $0.speedEnd }
        line("rpmLowest", "Engine speed, lowest", .rpm) { $0.rpmLowest }
        line("rpmHighest", "Engine speed, highest", .rpm) { $0.rpmHighest }
        line("boost", "Peak boost (estimated)", .boost) { $0.peakBoost }
        line("boostRPM", "Peak boost at", .rpm) { $0.peakBoostRPM }
        line("power", "Peak power (estimated)", .horsepower) { $0.peakPower }
        line("powerRPM", "Peak power at", .rpm) { $0.peakPowerRPM }
        line("torque", "Peak torque (estimated)", .torque) { $0.peakTorque }
        line("torqueRPM", "Peak torque at", .rpm) { $0.peakTorqueRPM }
        line("advanceLow", "Ignition advance, lowest", .degrees) { $0.advance?.lowest }
        line("advanceHigh", "Ignition advance, highest", .degrees) { $0.advance?.highest }
        line("ltb1Low", "Long trim, bank 1, lowest", .trim) { $0.longTrimBank1?.lowest }
        line("ltb1High", "Long trim, bank 1, highest", .trim) { $0.longTrimBank1?.highest }
        line("ltb2Low", "Long trim, bank 2, lowest", .trim) { $0.longTrimBank2?.lowest }
        line("ltb2High", "Long trim, bank 2, highest", .trim) { $0.longTrimBank2?.highest }
        line("stb1Low", "Short trim, bank 1, lowest", .trim) { $0.shortTrimBank1?.lowest }
        line("stb1High", "Short trim, bank 1, highest", .trim) { $0.shortTrimBank1?.highest }
        line("stb2Low", "Short trim, bank 2, lowest", .trim) { $0.shortTrimBank2?.lowest }
        line("stb2High", "Short trim, bank 2, highest", .trim) { $0.shortTrimBank2?.highest }
        line("o2Low", "O2 sensor, lowest", .volts) { $0.o2Voltage?.lowest }
        line("o2High", "O2 sensor, highest", .volts) { $0.o2Voltage?.highest }
        line("intakeStart", "Intake air at start", .temperature) { $0.intakeStart }
        line("intakeEnd", "Intake air at end", .temperature) { $0.intakeEnd }
        line("intakeRise", "Intake air rise", .temperatureChange) { $0.intakeRise }
        line("coolantEnd", "Coolant at end", .temperature) { $0.coolantEnd }
        line("atfEnd", "Transmission fluid at end", .temperature) { $0.transmissionEnd }

        for (key, title) in shiftKeys(a, b) {
            line("shift-" + key, "Shift " + title, .rpm) { report in
                shift(in: report, key: key)?.rpmBefore
            }
        }

        line("rows", "Readings a second", .rowsPerSecond) { $0.rowsPerSecond }
        return rows
    }

    /// The shifts of both pulls, matched by gears where both have them, by order
    /// otherwise: keys in order, with their titles.
    static func shiftKeys(_ a: PullReport, _ b: PullReport) -> [(key: String, title: String)] {
        var keys: [(key: String, title: String)] = []
        for report in [a, b] {
            for (index, shift) in report.shifts.enumerated() {
                let key = shiftKey(shift, index: index)
                if !keys.contains(where: { $0.key == key }) {
                    let title = shift.fromGear != nil && shift.toGear != nil
                        ? PullFormat.shiftTitle(shift, number: index + 1)
                        : String(index + 1)
                    keys.append((key, title))
                }
            }
        }
        return keys
    }

    static func shiftKey(_ shift: PullShift, index: Int) -> String {
        if let from = shift.fromGear, let to = shift.toGear {
            return "\(from)-\(to)"
        }
        return "n\(index + 1)"
    }

    static func shift(in report: PullReport, key: String) -> PullShift? {
        for (index, shift) in report.shifts.enumerated() where shiftKey(shift, index: index) == key {
            return shift
        }
        return nil
    }
}
