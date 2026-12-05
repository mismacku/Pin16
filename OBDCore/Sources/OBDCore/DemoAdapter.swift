import Foundation

/// A stand-in adapter for the Simulator and the tests. It answers the set-up commands
/// like an ELM327 and replays one real pass of the truck's `21 xx` blocks, with the
/// standard requests from the same drive, so the screens have true-to-life numbers
/// without a truck.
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

    /// Standard service `01` requests, by request: the reply data, starting with the
    /// echoed PID. `0133` is barometric pressure, 0x51 = 81 kPa. `0134` and `0138` are
    /// the two air-fuel sensors at a steady cruise: lambda 0.9998 and 1.0001, with no
    /// sensor current.
    public static let capturedPIDs: [String: String] = [
        "0133": "3351",
        "0134": "347ffb8000",
        "0138": "3880048000",
    ]

    /// A made-up VIN for the demo. It is not a real vehicle's.
    public static let demoVIN = "DEMO0TACOMA000001"

    public static func makeTransport() -> ScriptedTransport {
        ScriptedTransport(respond: { DemoAdapter.respond(to: $0) })
    }

    /// The adapter's output for one command line, without the prompt.
    public static func respond(to command: String) -> String {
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
                  let hex = capturedBlocks[command.uppercased()],
                  let data = bytes(fromHex: hex) else { return "NO DATA" }
            return frames([0x61] + data)

        case 0x01:
            guard request.count == 2,
                  let hex = capturedPIDs[command.uppercased()],
                  let data = bytes(fromHex: hex) else { return "NO DATA" }
            return frames([0x41] + data)

        case 0x03, 0x07, 0x0A:
            // No codes stored: positive response, count 0.
            return frames([service + 0x40, 0x00])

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
