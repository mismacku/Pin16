import Foundation

/// How a Mode 06 test's value, minimum and maximum turn into a quantity: the standard
/// unit-and-scaling ids of SAE J1979 / ISO 15031-5. Ids 01–7F are unsigned, 80–FE signed
/// (two's complement).
public struct UnitScaling: Equatable, Sendable {
    public let signed: Bool
    public let scale: Double
    public let offset: Double
    /// The ECU's unit, one `DiagnosticUnits.display` understands; empty for a bare number.
    public let unit: String

    public func value(_ raw: UInt16) -> Double {
        let number = signed ? Double(Int16(bitPattern: raw)) : Double(raw)
        return number * scale + offset
    }

    /// Only the ids this app is sure of. Any other id is shown raw, never guessed: that
    /// includes 2E (a true/false flag), 3F and up, and the signed ids not listed here.
    public static func standard(_ id: UInt8) -> UnitScaling? {
        if let entry = unsigned[id] {
            return UnitScaling(signed: false, scale: entry.scale, offset: entry.offset, unit: entry.unit)
        }
        if let entry = signedIDs[id] {
            return UnitScaling(signed: true, scale: entry.scale, offset: 0, unit: entry.unit)
        }
        return nil
    }

    /// Whether the id's numbers are two's complement. True of the whole 80–FE range, so
    /// it holds for raw values too.
    public static func isSigned(_ id: UInt8) -> Bool {
        id >= 0x80
    }

    private typealias Entry = (scale: Double, offset: Double, unit: String)

    private static let unsigned: [UInt8: Entry] = [
        0x01: (1, 0, ""),
        0x02: (0.1, 0, ""),
        0x03: (0.01, 0, ""),
        0x04: (0.001, 0, ""),
        0x05: (0.0000305, 0, ""),
        0x06: (0.000305, 0, ""),
        0x07: (0.25, 0, "rpm"),
        0x08: (0.01, 0, "km/h"),
        0x09: (1, 0, "km/h"),
        0x0A: (0.122, 0, "mV"),
        0x0B: (0.001, 0, "V"),
        0x0C: (0.01, 0, "V"),
        0x0D: (0.00390625, 0, "mA"),
        0x0E: (0.001, 0, "A"),
        0x0F: (0.01, 0, "A"),
        0x10: (1, 0, "ms"),
        0x11: (100, 0, "ms"),
        0x12: (1, 0, "s"),
        0x13: (1, 0, "m\u{3A9}"),
        0x14: (1, 0, "\u{3A9}"),
        0x15: (1, 0, "k\u{3A9}"),
        0x16: (0.1, -40, "C"),
        0x17: (0.01, 0, "kPa"),
        0x18: (0.0117, 0, "kPa"),
        0x19: (0.079, 0, "kPa"),
        0x1A: (1, 0, "kPa"),
        0x1B: (10, 0, "kPa"),
        0x1C: (0.01, 0, "deg"),
        0x1D: (0.5, 0, "deg"),
        0x1E: (0.0000305, 0, "\u{3BB}"),
        0x1F: (0.05, 0, ":1"),
        0x20: (0.00390625, 0, ""),
        0x21: (1, 0, "mHz"),
        0x22: (1, 0, "Hz"),
        0x23: (1, 0, "kHz"),
        0x24: (1, 0, "counts"),
        0x25: (1, 0, "km"),
        0x26: (0.1, 0, "mV/ms"),
        0x27: (0.01, 0, "g/s"),
        0x28: (1, 0, "g/s"),
        0x29: (0.25, 0, "Pa/s"),
        0x2A: (0.001, 0, "kg/h"),
        0x2B: (1, 0, "switches"),
        0x2C: (0.01, 0, "g/cyl"),
        0x2D: (0.01, 0, "mg/stroke"),
        0x2F: (0.01, 0, "%"),
        0x30: (0.001526, 0, "%"),
        0x31: (0.001, 0, "L"),
        0x32: (0.0000305, 0, "in"),
        0x33: (0.00024414, 0, "\u{3BB}"),
        0x34: (1, 0, "min"),
        0x35: (10, 0, "ms"),
        0x36: (0.01, 0, "g"),
        0x37: (0.1, 0, "g"),
        0x38: (1, 0, "g"),
        0x39: (0.01, -327.68, "%"),
        0x3A: (0.001, 0, "g"),
        0x3B: (0.0001, 0, "g"),
        0x3C: (0.1, 0, "\u{3BC}s"),
        0x3D: (0.01, 0, "mA"),
        0x3E: (0.00006103516, 0, "mm\u{B2}"),
    ]

    private static let signedIDs: [UInt8: (scale: Double, unit: String)] = [
        0x81: (1, ""),
        0x82: (0.1, ""),
        0x83: (0.01, ""),
        0x84: (0.001, ""),
        0x85: (0.0000305, ""),
        0x86: (0.000305, ""),
        0x8A: (0.122, "mV"),
        0x8B: (0.001, "V"),
        0x8C: (0.01, "V"),
        0x8D: (0.00390625, "mA"),
        0x8E: (0.001, "A"),
        0x90: (1, "ms"),
        0x96: (0.1, "C"),
        0x9C: (0.01, "deg"),
        0x9D: (0.5, "deg"),
        0xA8: (1, "g/s"),
        0xA9: (0.25, "Pa/s"),
        0xAF: (0.01, "%"),
        0xB0: (0.003052, "%"),
        0xFD: (0.001, "kPa"),
        0xFE: (0.25, "Pa"),
    ]
}

/// One test result from a Mode 06 record: on CAN, nine bytes of monitor id, test id,
/// unit-and-scaling id, then value, minimum and maximum, two bytes each.
public struct MonitorTest: Identifiable, Equatable, Sendable {
    public let monitorID: UInt8
    public let testID: UInt8
    public let scalingID: UInt8
    public let rawValue: UInt16
    public let rawMinimum: UInt16
    public let rawMaximum: UInt16

    public var id: String { String(format: "%02X-%02X", monitorID, testID) }

    /// The standard scaling, or nil when the numbers can only be shown raw.
    public var scaling: UnitScaling? { UnitScaling.standard(scalingID) }

    /// A test passes when minimum ≤ value ≤ maximum. Signed ids compare as signed, raw
    /// or not, since every scaling is a positive factor and keeps the order.
    public var passed: Bool {
        if UnitScaling.isSigned(scalingID) {
            let value = Int16(bitPattern: rawValue)
            return Int16(bitPattern: rawMinimum) <= value && value <= Int16(bitPattern: rawMaximum)
        }
        return rawMinimum <= rawValue && rawValue <= rawMaximum
    }

    public var title: String {
        MonitorNames.test(testID, monitor: monitorID)
    }

    public var valueText: String { text(rawValue) }
    public var minimumText: String { text(rawMinimum) }
    public var maximumText: String { text(rawMaximum) }

    /// One number as the screen shows it: scaled into imperial units, or the raw number
    /// with "raw" beside it when the scaling id is not one this app is sure of.
    public func text(_ raw: UInt16) -> String {
        guard let scaling = scaling else {
            let number = UnitScaling.isSigned(scalingID) ? Int(Int16(bitPattern: raw)) : Int(raw)
            return "\(number) raw"
        }
        let shown = DiagnosticUnits.display(scaling.value(raw), unit: scaling.unit)
        // One bit's worth in the displayed unit sets the decimal places.
        let step = DiagnosticUnits.display(scaling.scale, unit: scaling.unit).value
            - DiagnosticUnits.display(0, unit: scaling.unit).value
        return DiagnosticUnits.text(shown, decimals: DiagnosticUnits.decimals(forResolution: step))
    }

    /// Splits the reply data to `06 <monitor>` into its records. Nil if the data is not
    /// whole records for that monitor.
    public static func records(_ data: [UInt8], monitor: UInt8) -> [MonitorTest]? {
        guard !data.isEmpty, data.count % 9 == 0 else { return nil }
        var out: [MonitorTest] = []
        var index = 0
        while index < data.count {
            let r = Array(data[index..<(index + 9)])
            guard r[0] == monitor else { return nil }
            out.append(MonitorTest(
                monitorID: r[0], testID: r[1], scalingID: r[2],
                rawValue: UInt16(r[3]) << 8 | UInt16(r[4]),
                rawMinimum: UInt16(r[5]) << 8 | UInt16(r[6]),
                rawMaximum: UInt16(r[7]) << 8 | UInt16(r[8])
            ))
            index += 9
        }
        return out
    }
}

/// One monitor's results.
public struct MonitorResult: Identifiable, Equatable, Sendable {
    public let monitorID: UInt8
    public let tests: [MonitorTest]

    public var id: UInt8 { monitorID }
    public var name: String { MonitorNames.monitor(monitorID) }
    public var passed: Bool { tests.allSatisfy(\.passed) }
}

/// What a full Mode 06 scan brought back.
public struct MonitorScan: Equatable, Sendable {
    /// Every monitor the bitmaps listed, in order.
    public var supported: [UInt8] = []
    /// The monitors that answered, in order.
    public var results: [MonitorResult] = []
    /// Why a listed monitor has no results, by monitor id.
    public var failures: [UInt8: String] = [:]

    public init() {}

    public var testCount: Int { results.reduce(0) { $0 + $1.tests.count } }
    public var failedTestCount: Int { results.reduce(0) { $0 + $1.tests.filter { !$0.passed }.count } }
}

/// How far a Mode 06 scan has got. `total` is 0 while the bitmaps are still being read.
public struct MonitorScanProgress: Equatable, Sendable {
    public let done: Int
    public let total: Int

    public init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }
}

/// The standard names of the Mode 06 monitors and of the misfire tests. Ids not listed
/// here are shown by number.
public enum MonitorNames {

    public static func monitor(_ id: UInt8) -> String {
        switch id {
        case 0x01...0x10:
            return "Oxygen sensor, " + bankSensor(Int(id) - 0x01)
        case 0x21...0x24:
            return "Catalyst, bank \(Int(id) - 0x20)"
        case 0x31...0x34:
            return "EGR, bank \(Int(id) - 0x30)"
        case 0x35...0x38:
            return "VVT, bank \(Int(id) - 0x34)"
        case 0x39:
            return "EVAP (cap off)"
        case 0x3A:
            return "EVAP (0.090\")"
        case 0x3B:
            return "EVAP (0.040\")"
        case 0x3C:
            return "EVAP (0.020\")"
        case 0x3D:
            return "EVAP purge flow"
        case 0x41...0x50:
            return "Oxygen sensor heater, " + bankSensor(Int(id) - 0x41)
        case 0x61...0x64:
            return "Heated catalyst, bank \(Int(id) - 0x60)"
        case 0x71...0x74:
            return "Secondary air \(Int(id) - 0x70)"
        case 0x81...0x84:
            return "Fuel system, bank \(Int(id) - 0x80)"
        case 0x85...0x86:
            return "Boost pressure control, bank \(Int(id) - 0x84)"
        case 0xA1:
            return "Misfire, general"
        case 0xA2...0xAD:
            return "Misfire, cylinder \(Int(id) - 0xA1)"
        default:
            return "Monitor " + String(format: "%02X", id)
        }
    }

    public static func test(_ id: UInt8, monitor: UInt8) -> String {
        if isMisfire(monitor) {
            if id == 0x0B { return "Average over the last 10 driving cycles" }
            if id == 0x0C { return "This driving cycle" }
        }
        return "Test " + String(format: "%02X", id)
    }

    private static func isMisfire(_ monitor: UInt8) -> Bool {
        (0xA1...0xAD).contains(monitor)
    }

    /// Four sensors per bank: 0 is bank 1 sensor 1, 4 is bank 2 sensor 1.
    private static func bankSensor(_ index: Int) -> String {
        "bank \(index / 4 + 1) sensor \(index % 4 + 1)"
    }
}
