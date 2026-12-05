import Foundation

/// One standard PID's value, decoded and ready for the screen.
public struct PIDReading: Identifiable, Equatable, Sendable {
    public enum Value: Equatable, Sendable {
        /// A number in the ECU's own (metric) unit.
        case number(Double, unit: String, decimals: Int)
        /// A state put into words, such as the fuel system's loop status.
        case text(String)
    }

    public let pid: UInt8
    public let title: String
    public let value: Value

    public var id: UInt8 { pid }

    /// The value as the screen shows it, in imperial units.
    public var displayText: String {
        switch value {
        case .number(let number, let unit, let decimals):
            return DiagnosticUnits.text(DiagnosticUnits.display(number, unit: unit), decimals: decimals)
        case .text(let words):
            return words
        }
    }
}

/// How to decode one standard PID (SAE J1979, service 01 and 02).
public struct PIDDefinition: Sendable {
    public let pid: UInt8
    public let title: String
    /// The ECU's unit, one `DiagnosticUnits.display` understands.
    public let unit: String
    /// Data bytes after the PID (and, in a freeze frame, the frame number).
    public let width: Int
    /// Decimal places in the displayed (imperial) unit.
    public let decimals: Int
    let formula: @Sendable ([UInt8]) -> Double

    public func reading(_ bytes: [UInt8]) -> PIDReading? {
        guard bytes.count >= width else { return nil }
        return PIDReading(
            pid: pid, title: title,
            value: .number(formula(Array(bytes.prefix(width))), unit: unit, decimals: decimals)
        )
    }
}

/// The standard PIDs the freeze frame screen can show. Any other PID the truck stores is
/// listed by number rather than guessed at.
public enum StandardPIDs {

    /// Decodes a PID's data bytes (without the echoed PID or frame number).
    public static func reading(pid: UInt8, bytes: [UInt8]) -> PIDReading? {
        if pid == 0x03 {
            guard let first = bytes.first else { return nil }
            let second = bytes.count > 1 ? bytes[1] : 0
            return PIDReading(pid: pid, title: "Fuel system", value: .text(fuelSystemText(first, second)))
        }
        return table[pid]?.reading(bytes)
    }

    /// Whether `reading(pid:bytes:)` knows the PID.
    public static func canDecode(_ pid: UInt8) -> Bool {
        pid == 0x03 || table[pid] != nil
    }

    /// The fuel system's loop status (PID 03) in words. The second system is mentioned
    /// only when the ECU reports one.
    public static func fuelSystemText(_ first: UInt8, _ second: UInt8) -> String {
        if second == 0 {
            return loopStatus(first)
        }
        return "1: \(loopStatus(first)); 2: \(loopStatus(second))"
    }

    static func loopStatus(_ value: UInt8) -> String {
        switch value {
        case 0x00: return "Not reported"
        case 0x01: return "Open loop, engine not yet warm"
        case 0x02: return "Closed loop"
        case 0x04: return "Open loop, load or fuel cut"
        case 0x08: return "Open loop, system fault"
        case 0x10: return "Closed loop, oxygen sensor fault"
        default: return "Unknown (0x" + String(format: "%02X", value) + ")"
        }
    }

    public static let table: [UInt8: PIDDefinition] = {
        var out: [UInt8: PIDDefinition] = [:]
        for definition in definitions {
            out[definition.pid] = definition
        }
        return out
    }()

    /// The order the rows are shown in is the PID order.
    static let definitions: [PIDDefinition] = [
        percent(0x04, "Calculated load"),
        PIDDefinition(pid: 0x05, title: "Coolant temperature", unit: "C", width: 1, decimals: 0) { Double($0[0]) - 40 },
        trim(0x06, "Short-term fuel trim, bank 1"),
        trim(0x07, "Long-term fuel trim, bank 1"),
        trim(0x08, "Short-term fuel trim, bank 2"),
        trim(0x09, "Long-term fuel trim, bank 2"),
        PIDDefinition(pid: 0x0B, title: "Manifold pressure", unit: "kPa", width: 1, decimals: 2) { Double($0[0]) },
        PIDDefinition(pid: 0x0C, title: "Engine speed", unit: "rpm", width: 2, decimals: 0) { word($0) / 4 },
        PIDDefinition(pid: 0x0D, title: "Vehicle speed", unit: "km/h", width: 1, decimals: 0) { Double($0[0]) },
        PIDDefinition(pid: 0x0E, title: "Timing advance", unit: "deg", width: 1, decimals: 1) { Double($0[0]) / 2 - 64 },
        PIDDefinition(pid: 0x0F, title: "Intake air temperature", unit: "C", width: 1, decimals: 0) { Double($0[0]) - 40 },
        PIDDefinition(pid: 0x10, title: "Airflow", unit: "g/s", width: 2, decimals: 2) { word($0) / 100 },
        percent(0x11, "Throttle position"),
        PIDDefinition(pid: 0x1F, title: "Time since start", unit: "s", width: 2, decimals: 0) { word($0) },
        percent(0x2E, "Commanded evaporative purge"),
        PIDDefinition(pid: 0x33, title: "Barometric pressure", unit: "kPa", width: 1, decimals: 2) { Double($0[0]) },
        PIDDefinition(pid: 0x42, title: "Module voltage", unit: "V", width: 2, decimals: 2) { word($0) / 1000 },
        PIDDefinition(pid: 0x43, title: "Absolute load", unit: "%", width: 2, decimals: 1) { word($0) * 100 / 255 },
        PIDDefinition(pid: 0x44, title: "Commanded lambda", unit: "\u{3BB}", width: 2, decimals: 3) { word($0) * 2 / 65536 },
        percent(0x45, "Relative throttle position"),
        PIDDefinition(pid: 0x46, title: "Ambient air temperature", unit: "C", width: 1, decimals: 0) { Double($0[0]) - 40 },
        percent(0x47, "Throttle position B"),
        percent(0x49, "Accelerator pedal D"),
        percent(0x4A, "Accelerator pedal E"),
        percent(0x4C, "Commanded throttle"),
    ]

    /// A one-byte value where 255 is 100%.
    private static func percent(_ pid: UInt8, _ title: String) -> PIDDefinition {
        PIDDefinition(pid: pid, title: title, unit: "%", width: 1, decimals: 1) { Double($0[0]) * 100 / 255 }
    }

    /// A one-byte fuel trim: 128 is 0%, each step 100/128 %.
    private static func trim(_ pid: UInt8, _ title: String) -> PIDDefinition {
        PIDDefinition(pid: pid, title: title, unit: "%", width: 1, decimals: 1) { (Double($0[0]) - 128) * 100 / 128 }
    }

    private static func word(_ bytes: [UInt8]) -> Double {
        Double(Int(bytes[0]) << 8 | Int(bytes[1]))
    }
}

/// The freeze frame: the values the ECU kept from the moment it stored a code.
public struct FreezeFrame: Equatable, Sendable {
    /// The code that stored the frame; nil when no frame is stored.
    public var code: DTC?
    /// The decoded values, in PID order.
    public var readings: [PIDReading]
    /// PIDs the frame holds that this app does not decode.
    public var undecoded: [UInt8]
    /// PIDs the bitmaps listed that did not answer.
    public var unanswered: [UInt8]

    public init(code: DTC?, readings: [PIDReading] = [], undecoded: [UInt8] = [], unanswered: [UInt8] = []) {
        self.code = code
        self.readings = readings
        self.undecoded = undecoded
        self.unanswered = unanswered
    }

    /// The bytes of a service 02 reply after the echoed PID and the frame number, or nil
    /// if the reply is for another PID or frame. On CAN a reply reads `42 <pid> <frame>
    /// <data…>`, and `request` returns it from the PID on.
    public static func payload(_ data: [UInt8], pid: UInt8, frame: UInt8 = 0) -> [UInt8]? {
        guard data.count >= 2, data[0] == pid, data[1] == frame else { return nil }
        return Array(data.dropFirst(2))
    }

    /// The code in the reply to `02 02 00`; nil for 0000, which means no frame is stored.
    public static func code(fromPID02 bytes: [UInt8]) -> DTC? {
        guard bytes.count >= 2, bytes[0] != 0 || bytes[1] != 0 else { return nil }
        return DTC(code: DTCDecoder.code(bytes[0], bytes[1]))
    }
}
