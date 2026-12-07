import Foundation

/// A stand-in adapter for the Simulator and the tests. It answers the set-up commands
/// like an ELM327 and replays one real pass of the truck's `21 xx` blocks, with the
/// standard requests from the same drive, so the screens have true-to-life numbers
/// without a truck. The diagnostics answers (a fault code, readiness, freeze frame,
/// monitor tests) are made up, in the formats the truck uses.
///
/// The demo starts with one misfire code stored, so there is something to look at and
/// to clear. A transport from `makeTransport()` remembers being cleared and then answers
/// as an ECU does afterwards (see `respond(to:cleared:)`).
public enum DemoAdapter {

    /// One pass captured from the truck on 2026-10-29: cruising at 42 mph in 4th. Each
    /// value is the reply data, starting with the echoed block id.
    public static let capturedBlocks: [String: String] = [
        "2101": "01ba002f0b5446517c3d9b44054e0a398e28513737023804ef33ba",
        "2103": "03040480728071b60000010202",
        "2104": "0480006dd2485171e64f816dd27fa071e67fb6bfffc3ff",
        "2105": "053fc317de17de12001200",
        "2125": "2500000018000000",
        "2151": "51000004cc01002b7c465f5f444400013be704bf00a0808494328000800080000000",
        "2182": "825fa06400",
        "2185": "85040010",
        "21AD": "ad0000c000411cec00c0010a21fd",
    ]

    /// The knock block (`2137`) and the misfire block (`2145`), which that pass did not
    /// read. Made up, in the layouts the rules file decodes, and not from the truck:
    /// `2137` holds a knock learned value of 21.0 degrees, no knock feedback and no fuel
    /// cut; `2145` holds no misfires and a firing count of 288.
    public static let madeUpBlocks: [String: String] = [
        "2137": "37a06a000082a08000" + "000000000000004100" + "84",
        "2145": "45010000000000000000000120a50080",
    ]

    /// A `21 xx` block's reply data for the demo: the captured pass, then the made-up
    /// blocks.
    public static func block(_ key: String) -> String? {
        capturedBlocks[key] ?? madeUpBlocks[key]
    }

    /// Standard service `01` requests, by request: the reply data, starting with the
    /// echoed PID. `0133` is barometric pressure, 0x51 = 81 kPa. `0134` and `0138` are
    /// the two air-fuel sensors at a steady cruise: lambda 0.9998 and 1.0001, with no
    /// sensor current.
    public static let capturedPIDs: [String: String] = [
        "0133": "3351",
        "0134": "347ffb8000",
        "0138": "3880048000",
    ]

    /// Made-up diagnostics answers for the demo, by request: the reply data, starting
    /// with the echoed PID. They are not from the truck. `0101`: lamp on, one code,
    /// spark ignition; misfire, fuel system and components complete; catalyst,
    /// evaporative system, oxygen sensor and its heater supported, with the catalyst and
    /// evaporative system still incomplete. `0121`: 37 km with the lamp on. `0131`:
    /// 1234 km since codes were cleared. `0130`: 42 warm-ups. `0141`: this drive, the
    /// catalyst and oxygen sensor monitors not yet finished. `014E` is left unanswered,
    /// as a truck may.
    public static let demoDiagnosticPIDs: [String: String] = [
        "0101": "0181076505",
        "0121": "210025",
        "0131": "3104d2",
        "0130": "302a",
        "0141": "4100076521",
    ]

    /// The same requests just after the codes have been cleared: lamp off, no codes,
    /// every supported monitor incomplete again, and the counters back at zero.
    public static let demoClearedPIDs: [String: String] = [
        "0101": "0100776565",
        "0121": "210000",
        "0131": "310000",
        "0130": "3000",
        "0141": "4100076565",
    ]

    /// The demo's one fault code: P0300, random misfire, the code its freeze frame was
    /// stored for. It is stored and permanent, and not pending.
    public static let demoCode: [UInt8] = [0x03, 0x00]

    /// The demo's one stored freeze frame (frame 0), by PID: the data bytes after the PID
    /// and frame number. Made up: a random misfire (P0300) at a warm idle. The bitmaps
    /// (`02 00 00`, `02 20 00`, `02 40 00`) are built from this list.
    public static let demoFreezeFrame: [UInt8: [UInt8]] = [
        0x02: [0x03, 0x00],        // P0300
        0x03: [0x02, 0x00],        // closed loop
        0x04: [0x4D],              // load 30.2%
        0x05: [0x7B],              // coolant 83 C
        0x06: [0x83],              // short-term trim bank 1 +2.3%
        0x07: [0x7E],              // long-term trim bank 1 -1.6%
        0x08: [0x85],              // short-term trim bank 2 +3.9%
        0x09: [0x80],              // long-term trim bank 2 0%
        0x0C: [0x0B, 0xB8],        // 750 rpm
        0x0D: [0x00],              // 0 km/h
        0x0E: [0x8C],              // 6 degrees advance
        0x0F: [0x3C],              // intake air 20 C
        0x10: [0x01, 0x90],        // 4.00 g/s
        0x11: [0x24],              // throttle 14.1%
        0x1F: [0x00, 0x5A],        // 90 s since start
        0x33: [0x51],              // 81 kPa
        0x42: [0x36, 0xB0],        // 14.000 V
        0x44: [0x80, 0x00],        // lambda 1
    ]

    /// The demo's Mode 06 results, by monitor: whole 9-byte records (monitor, test,
    /// unit-and-scaling id, value, minimum, maximum). Made up, in the layout the truck
    /// uses: oxygen sensor bank 1 sensor 1 (01), catalyst bank 1 (21), and misfire
    /// general (A1) and cylinders 1 to 6 (A2–A7), with a few misfires on cylinders 3
    /// and 5. Every test passes. The bitmaps (`06 00` … `06 A0`) are built from this list.
    public static let demoMonitors: [UInt8: String] = [
        0x01: "01918d0010ff800080" + "01938a03e800007fff" + "01948a006400007fff"
            + "019590004e00000190" + "019690003c00000190",
        0x21: "21a9860a3d04007fff",
        0xA1: "a10b2400030000ffff" + "a10c2400020000ffff",
        0xA2: "a20b2400000000ffff" + "a20c2400000000ffff",
        0xA3: "a30b2400000000ffff" + "a30c2400000000ffff",
        0xA4: "a40b2400020000ffff" + "a40c2400010000ffff",
        0xA5: "a50b2400000000ffff" + "a50c2400000000ffff",
        0xA6: "a60b2400010000ffff" + "a60c2400010000ffff",
        0xA7: "a70b2400000000ffff" + "a70c2400000000ffff",
    ]

    /// A made-up VIN for the demo. It is not a real vehicle's.
    public static let demoVIN = "DEMO0TACOMA000001"

    /// A demo adapter that remembers having its codes cleared, for as long as it lives.
    /// With `driving`, its live-data blocks follow `DemoDrive` from the moment it is
    /// made, round and round, in place of the one captured pass.
    public static func makeTransport(driving: Bool = false) -> ScriptedTransport {
        let memory = DemoMemory(drive: driving ? (try? Rules.bundled()) : nil)
        return ScriptedTransport(respond: { memory.respond(to: $0) })
    }

    /// The adapter's output for one command line, without the prompt.
    ///
    /// `cleared` is whether the codes have been cleared (service 04) since they were set.
    /// After a clear the stored code, the freeze frame and the lamp are gone, readiness
    /// starts over, and the monitor tests report zeros until they have run again. The
    /// permanent code stays, as it does on a truck until the fault has stayed away.
    public static func respond(to command: String, cleared: Bool = false) -> String {
        if command.hasPrefix("AT") {
            switch command {
            case "ATZ", "ATI":
                return "ELM327 v1.4 (demo)"
            case "ATRV":
                return "13.2V"
            case "ATDPN":
                return "6"
            default:
                return "OK"
            }
        }

        guard let request = bytes(fromHex: command), let service = request.first else {
            return "?"
        }

        switch service {
        case 0x21:
            guard request.count == 2,
                  let hex = block(command.uppercased()),
                  let data = bytes(fromHex: hex) else { return "NO DATA" }
            return frames([0x61] + data)

        case 0x01:
            let key = command.uppercased()
            let diagnostics = cleared ? demoClearedPIDs : demoDiagnosticPIDs
            guard request.count == 2,
                  let hex = capturedPIDs[key] ?? diagnostics[key],
                  let data = bytes(fromHex: hex) else { return "NO DATA" }
            return frames([0x41] + data)

        case 0x02:
            // Only frame 0 is stored.
            guard request.count == 3, request[2] == 0x00 else { return "NO DATA" }
            let pid = request[1]
            if cleared {
                // No frame is stored: the code that stored one reads 0000.
                return pid == 0x02 ? frames([0x42, 0x02, 0x00, 0x00, 0x00]) : "NO DATA"
            }
            if SupportBitmap.isBitmapID(pid) {
                let bitmap = SupportBitmap.bytes(base: pid, ids: demoFreezeFrameIDs)
                return frames([0x42, pid, 0x00] + bitmap)
            }
            guard let data = demoFreezeFrame[pid] else { return "NO DATA" }
            return frames([0x42, pid, 0x00] + data)

        case 0x06:
            guard request.count == 2 else { return "NO DATA" }
            let monitor = request[1]
            if SupportBitmap.isBitmapID(monitor) {
                let bitmap = SupportBitmap.bytes(base: monitor, ids: demoMonitorIDs)
                return frames([0x46, monitor] + bitmap)
            }
            guard let hex = demoMonitors[monitor], let data = bytes(fromHex: hex) else { return "NO DATA" }
            return frames([0x46] + (cleared ? notYetRun(data) : data))

        case 0x03:
            // Stored: the one code, until it is cleared.
            return frames(cleared ? [0x43, 0x00] : [0x43, 0x01] + demoCode)

        case 0x07:
            // Nothing pending: positive response, count 0.
            return frames([0x47, 0x00])

        case 0x0A:
            // Permanent: a clear does not remove it.
            return frames([0x4A, 0x01] + demoCode)

        case 0x04:
            // The clear itself: a positive response with nothing after it.
            guard request.count == 1 else { return "NO DATA" }
            return frames([0x44])

        case 0x09:
            guard request.count == 2 else { return "NO DATA" }
            if request[1] == 0x02 {
                return frames([0x49, 0x02, 0x01] + Array(demoVIN.utf8))
            }
            if request[1] == 0x04 {
                var calibration = Array("DEMO-CAL-0001".utf8)
                while calibration.count < 16 { calibration.append(0x00) }
                return frames([0x49, 0x04, 0x01] + calibration)
            }
            return "NO DATA"

        default:
            return "NO DATA"
        }
    }

    /// The freeze frame's PIDs, with the bitmap ids that chain to the bitmaps after them.
    static var demoFreezeFrameIDs: [UInt8] {
        withChain(Array(demoFreezeFrame.keys))
    }

    /// The monitors, with the bitmap ids that chain to the bitmaps after them.
    static var demoMonitorIDs: [UInt8] {
        withChain(Array(demoMonitors.keys))
    }

    /// `ids` plus every bitmap id (20, 40 …) below the highest of them, so a reader
    /// that follows the chain reaches each one.
    static func withChain(_ ids: [UInt8]) -> [UInt8] {
        let highest = ids.max() ?? 0
        let chain = stride(from: 0x20, to: Int(highest), by: 0x20).map { UInt8($0) }
        return (ids + chain).sorted()
    }

    /// Monitor test records as an ECU reports them before a test has run since a clear:
    /// the value and both limits are zero. Each record is nine bytes, the last six of
    /// which are those three numbers.
    static func notYetRun(_ records: [UInt8]) -> [UInt8] {
        var out = records
        for index in out.indices where index % 9 >= 3 {
            out[index] = 0x00
        }
        return out
    }

    static func frames(_ payload: [UInt8]) -> String {
        ELMFormatter.lines(for: payload, id: 0x7E8).joined(separator: "\r")
    }

    /// Parses "2101" or "01ba00..." into bytes. Returns nil for anything else.
    public static func bytes(fromHex text: String) -> [UInt8]? {
        let characters = Array(text)
        guard !characters.isEmpty, characters.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var index = 0
        while index < characters.count {
            guard let byte = UInt8(String(characters[index...(index + 1)]), radix: 16) else { return nil }
            out.append(byte)
            index += 2
        }
        return out
    }
}

/// What one demo adapter remembers between requests: whether its codes were cleared,
/// and, if it is playing `DemoDrive`, when that began.
final class DemoMemory: @unchecked Sendable {
    private let lock = NSLock()
    private var cleared = false
    /// The rules the drive's values are written into the blocks by, or nil for the one
    /// captured pass.
    private let drive: Rules?
    private let started = Date()

    init(drive: Rules? = nil) {
        self.drive = drive
    }

    func respond(to command: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let rules = drive, command.count == 4, command.hasPrefix("21"),
           let block = DemoDrive.blocks(at: Date().timeIntervalSince(started), rules: rules)[command.uppercased()] {
            return DemoAdapter.frames([0x61] + block)
        }
        let reply = DemoAdapter.respond(to: command, cleared: cleared)
        if command == "04" {
            cleared = true
        }
        return reply
    }
}
