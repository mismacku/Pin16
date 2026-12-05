import Foundation

// Diagnostics beyond fault codes: readiness (service 01), the freeze frame (service 02)
// and the on-board monitor test results (service 06). Formats follow SAE J1979 /
// ISO 15031-5. The requests are in `DiagnosticReads.swift`; this file and its two
// companions only decode replies, so all of it can be tested without a truck.

// MARK: Supported-id bitmaps

/// The "which ids do you support" replies: `01 00`, `02 00 00`, `06 00` and every 0x20th
/// id after them. Four bytes, most significant bit first, cover the 32 ids after the base;
/// the last of them says whether the next bitmap is worth asking for.
public enum SupportBitmap {

    /// The ids the four bytes after `base` mark as supported, in order.
    public static func ids(base: UInt8, bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        for (index, byte) in bytes.prefix(4).enumerated() {
            for bit in 0..<8 where byte & (0x80 >> UInt8(bit)) != 0 {
                let id = Int(base) + index * 8 + bit + 1
                if id <= 0xFF {
                    out.append(UInt8(id))
                }
            }
        }
        return out
    }

    /// Whether `id` is a bitmap id itself (00, 20, 40 … E0) rather than a value.
    public static func isBitmapID(_ id: UInt8) -> Bool {
        id % 0x20 == 0
    }

    /// The four bytes that mark `ids` as supported after `base`. The demo adapter builds
    /// its bitmaps with this, so they always agree with what it answers.
    public static func bytes(base: UInt8, ids: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0, 0, 0, 0]
        for id in ids where id > base && Int(id) <= Int(base) + 32 {
            let offset = Int(id) - Int(base) - 1
            out[offset / 8] |= 0x80 >> UInt8(offset % 8)
        }
        return out
    }
}

// MARK: Readiness (01 01 and 01 41)

/// The emissions monitors the readiness reply reports on.
public enum ReadinessMonitor: String, CaseIterable, Sendable {
    // Continuous: they run all the time the engine does.
    case misfire
    case fuelSystem
    case components
    // Run once per drive, when their conditions are met (spark ignition).
    case catalyst
    case heatedCatalyst
    case evaporativeSystem
    case secondaryAir
    case acRefrigerant
    case oxygenSensor
    case oxygenSensorHeater
    case egr

    public var title: String {
        switch self {
        case .misfire: return "Misfire"
        case .fuelSystem: return "Fuel system"
        case .components: return "Comprehensive components"
        case .catalyst: return "Catalyst"
        case .heatedCatalyst: return "Heated catalyst"
        case .evaporativeSystem: return "Evaporative system"
        case .secondaryAir: return "Secondary air"
        case .acRefrigerant: return "A/C refrigerant"
        case .oxygenSensor: return "Oxygen sensor"
        case .oxygenSensorHeater: return "Oxygen sensor heater"
        case .egr: return "EGR"
        }
    }

    /// Byte B's bit for the continuous three; byte C's (supported) and D's (incomplete)
    /// bit for the spark-ignition ones.
    var bit: Int {
        switch self {
        case .misfire: return 0
        case .fuelSystem: return 1
        case .components: return 2
        case .catalyst: return 0
        case .heatedCatalyst: return 1
        case .evaporativeSystem: return 2
        case .secondaryAir: return 3
        case .acRefrigerant: return 4
        case .oxygenSensor: return 5
        case .oxygenSensorHeater: return 6
        case .egr: return 7
        }
    }

    var isContinuous: Bool {
        self == .misfire || self == .fuelSystem || self == .components
    }
}

/// One monitor's state. In `01 01` "supported" means the truck has the monitor and
/// "complete" that it has run since codes were last cleared; in `01 41` they mean enabled
/// and complete in this drive.
public struct MonitorReadiness: Identifiable, Equatable, Sendable {
    public let monitor: ReadinessMonitor
    public let supported: Bool
    public let complete: Bool

    public var id: String { monitor.rawValue }
    public var title: String { monitor.title }
}

/// The reply to `01 01`: the check-engine lamp, the stored-code count and the monitors.
public struct MonitorStatus: Equatable, Sendable {
    public let lampOn: Bool
    public let storedCodeCount: Int
    /// False for a diesel. Its once-per-drive monitors use bytes C and D differently and
    /// are not decoded here; the continuous three are.
    public let sparkIgnition: Bool
    /// Every monitor the reply covers, supported or not.
    public let monitors: [MonitorReadiness]

    /// Decodes the reply data to `01 01` (or `01 41`): the echoed PID, then A B C D.
    public static func decode(_ data: [UInt8]) -> MonitorStatus? {
        guard data.count >= 5 else { return nil }
        let a = data[1], b = data[2], c = data[3], d = data[4]
        let spark = b & 0x08 == 0
        return MonitorStatus(
            lampOn: a & 0x80 != 0,
            storedCodeCount: Int(a & 0x7F),
            sparkIgnition: spark,
            monitors: monitors(b: b, c: c, d: d, sparkIgnition: spark)
        )
    }

    static func monitors(b: UInt8, c: UInt8, d: UInt8, sparkIgnition: Bool) -> [MonitorReadiness] {
        ReadinessMonitor.allCases.compactMap { monitor in
            if monitor.isContinuous {
                let supported = b & (1 << UInt8(monitor.bit)) != 0
                let incomplete = b & (1 << UInt8(monitor.bit + 4)) != 0
                return MonitorReadiness(monitor: monitor, supported: supported, complete: !incomplete)
            }
            guard sparkIgnition else { return nil }
            let supported = c & (1 << UInt8(monitor.bit)) != 0
            let incomplete = d & (1 << UInt8(monitor.bit)) != 0
            return MonitorReadiness(monitor: monitor, supported: supported, complete: !incomplete)
        }
    }
}

/// Everything the readiness screen shows. The counters after the status are each a
/// request of their own and are nil when the truck does not answer it.
public struct Readiness: Equatable, Sendable {
    public var status: MonitorStatus
    /// `01 41`: the monitors enabled in this drive and whether each has finished.
    public var thisDrive: MonitorStatus?
    /// `01 21`, in km.
    public var kilometresWithLampOn: Int?
    /// `01 31`, in km.
    public var kilometresSinceCleared: Int?
    /// `01 30`.
    public var warmUpsSinceCleared: Int?
    /// `01 4E`.
    public var minutesSinceCleared: Int?

    public init(status: MonitorStatus) {
        self.status = status
    }

    public var milesWithLampOn: Double? {
        kilometresWithLampOn.map { Double($0) * DiagnosticUnits.milesPerKilometre }
    }

    public var milesSinceCleared: Double? {
        kilometresSinceCleared.map { Double($0) * DiagnosticUnits.milesPerKilometre }
    }

    /// Reads the one- or two-byte counter in a service 01 reply: the echoed PID, then
    /// the value, most significant byte first.
    public static func counter(_ data: [UInt8], pid: UInt8, width: Int) -> Int? {
        guard data.count >= 1 + width, data[0] == pid else { return nil }
        return data[1...width].reduce(0) { $0 << 8 | Int($1) }
    }
}

// MARK: Display

/// Units the diagnostics screens meet that `ImperialUnits` does not convert. Everything
/// else goes through `ImperialUnits` unchanged.
public enum DiagnosticUnits {

    public static let milesPerKilometre = 0.621371192

    /// The value in imperial units where there is one in common use; milliamps, volts,
    /// milliseconds and the like pass through.
    public static func display(_ value: Double, unit: String) -> DisplayValue {
        switch unit {
        case "km":
            return DisplayValue(value: value * milesPerKilometre, unit: "mi")
        case "L":
            return DisplayValue(value: value * 0.264172052, unit: "gal")
        case "g":
            return DisplayValue(value: value * 0.0352739619, unit: "oz")
        case "kg/h":
            return DisplayValue(value: value * 2.20462262, unit: "lb/h")
        case "Pa":
            return DisplayValue(value: value * 0.00401463, unit: "inH2O")
        case "Pa/s":
            return DisplayValue(value: value * 0.00401463, unit: "inH2O/s")
        default:
            return ImperialUnits.convert(value, unit: unit)
        }
    }

    /// "750 rpm", "30.2%", "-1.6 mA". `decimals` is clamped to 0…5.
    public static func text(_ value: DisplayValue, decimals: Int) -> String {
        let places = min(max(decimals, 0), 5)
        var number = String(format: "%.\(places)f", value.value)
        if number.hasPrefix("-"), number.dropFirst().allSatisfy({ $0 == "0" || $0 == "." }) {
            number.removeFirst() // no "-0.0"
        }
        if value.unit.isEmpty {
            return number
        }
        let tight = value.unit == "%" || value.unit == "°"
        return number + (tight ? "" : " ") + value.unit
    }

    /// Enough decimal places to show one step of `resolution`, the value of one bit in
    /// the displayed unit.
    public static func decimals(forResolution resolution: Double) -> Int {
        let step = abs(resolution)
        guard step > 0, step < 1 else { return 0 }
        return min(Int((-log10(step)).rounded(.up)), 5)
    }
}
