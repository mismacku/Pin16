import Foundation

/// One CAN frame as the adapter prints it with headers on (`ATH1`): `7E8 06 41 0C 1A F8 ...`.
public struct CANFrame: Equatable, Sendable {
    public let id: UInt32
    public let data: [UInt8]

    public init(id: UInt32, data: [UInt8]) {
        self.id = id
        self.data = data
    }
}

/// Turns an ELM327-style adapter's text output into ECU replies.
///
/// The adapter is run with headers on, so every data line is one raw CAN frame and the
/// ISO-TP reassembly (ISO 15765-2) is done here. That keeps the multi-frame `21 xx`
/// blocks independent of how a particular adapter clone formats long replies.
public enum ELMParser {

    // MARK: Lines

    /// Splits the adapter's output for one command (everything before the `>` prompt)
    /// into trimmed, non-empty lines.
    public static func lines(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: "\0", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "\r\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static let statusTexts = [
        "UNABLE TO CONNECT", "NO DATA", "CAN ERROR", "BUS ERROR", "BUS BUSY", "BUFFER FULL",
        "FB ERROR", "DATA ERROR", "RX ERROR", "STOPPED", "LV RESET", "ACT ALERT", "LP ALERT",
    ]

    /// The adapter's own status text, if a line carries one instead of (or beside) data.
    public static func adapterError(in lines: [String]) -> String? {
        for line in lines {
            let upper = line.uppercased()
            if upper == "?" {
                return "The adapter did not understand the command"
            }
            if upper.hasPrefix("ERR") {
                return "Adapter error: \(line)"
            }
            for text in statusTexts where upper.contains(text) {
                switch text {
                case "NO DATA":
                    return "No data: the ECU did not answer (is the ignition on?)"
                case "UNABLE TO CONNECT":
                    return "The adapter could not reach the vehicle bus (is the ignition on?)"
                default:
                    return "The adapter reported: \(text)"
                }
            }
        }
        return nil
    }

    // MARK: Frames

    /// Parses `7E8 10 1C 61 01 ...` or `7E8101C6101...` (11-bit header, spaces optional).
    /// Returns nil for anything that is not a frame line.
    public static func frame(fromLine line: String) -> CANFrame? {
        let compact = line.filter { $0 != " " }
        guard compact.count >= 5, (compact.count - 3) % 2 == 0 else { return nil }
        guard compact.allSatisfy({ $0.isHexDigit }) else { return nil }
        guard let id = UInt32(compact.prefix(3), radix: 16) else { return nil }

        var data: [UInt8] = []
        var index = compact.index(compact.startIndex, offsetBy: 3)
        while index < compact.endIndex {
            let next = compact.index(index, offsetBy: 2)
            guard let byte = UInt8(compact[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return CANFrame(id: id, data: data)
    }

    // MARK: ISO-TP

    /// Reassembles the ISO-TP messages one responder sent, in order.
    public static func messages(from frames: [CANFrame], responder: UInt32) throws -> [[UInt8]] {
        var out: [[UInt8]] = []
        var buffer: [UInt8] = []
        var expected = 0
        var nextSequence: UInt8 = 1

        for frame in frames where frame.id == responder {
            guard let pci = frame.data.first else { continue }
            switch pci >> 4 {
            case 0x0: // single frame
                let length = Int(pci & 0x0F)
                guard length >= 1, frame.data.count >= 1 + length else {
                    throw OBDError.malformed("short single frame")
                }
                out.append(Array(frame.data[1..<(1 + length)]))

            case 0x1: // first frame of a longer message
                guard frame.data.count >= 2 else {
                    throw OBDError.malformed("short first frame")
                }
                expected = (Int(pci & 0x0F) << 8) | Int(frame.data[1])
                buffer = Array(frame.data.dropFirst(2))
                nextSequence = 1

            case 0x2: // consecutive frame
                guard expected > 0 else { continue }
                guard (pci & 0x0F) == nextSequence else {
                    throw OBDError.malformed("frame out of sequence")
                }
                nextSequence = (nextSequence + 1) & 0x0F
                buffer.append(contentsOf: frame.data.dropFirst(1))

            default: // flow control or reserved
                continue
            }

            if expected > 0 && buffer.count >= expected {
                out.append(Array(buffer.prefix(expected)))
                buffer = []
                expected = 0
            }
        }

        if expected > 0 {
            throw OBDError.malformed("incomplete reply: \(buffer.count) of \(expected) bytes")
        }
        return out
    }

    // MARK: Matching the reply to the request

    /// Picks this request's reply out of the reassembled messages and returns its data:
    /// everything after the positive-response byte, so offset 0 is the echoed PID or
    /// block id. That is the same slice `toyotatune`'s logger stores, so the offsets in
    /// `rules.json` apply unchanged.
    public static func reply(to request: [UInt8], in messages: [[UInt8]]) throws -> [UInt8] {
        guard let service = request.first else { throw OBDError.noReply }
        var pending = false

        for message in messages {
            guard let first = message.first else { continue }

            if first == 0x7F {
                guard message.count >= 3 else {
                    throw OBDError.malformed("short negative response")
                }
                if message[1] != service { continue }       // a refusal of some other request
                if message[2] == 0x78 { pending = true; continue }
                throw OBDError.negativeResponse(service: message[1], code: message[2])
            }

            if first == service &+ 0x40 {
                if echoesIdentifier(service), request.count >= 2 {
                    // A late reply to an earlier request of the same service echoes
                    // another PID or block. Not ours.
                    if message.count < 2 || message[1] != request[1] { continue }
                }
                return Array(message.dropFirst())
            }
        }

        throw pending ? OBDError.responsePending : OBDError.noReply
    }

    /// Whether a positive reply to `service` echoes the request's second byte:
    /// 01 (41 <PID>), 06 (46 <id>) and 21 (61 <block>).
    public static func echoesIdentifier(_ service: UInt8) -> Bool {
        service == 0x01 || service == 0x06 || service == 0x21
    }
}

/// Builds the text an adapter prints for a reply. Used by the demo adapter and the tests.
public enum ELMFormatter {

    /// The frame lines (headers on, 8 data bytes each) for one ISO-TP message from `id`.
    public static func lines(for payload: [UInt8], id: UInt32, spaces: Bool = false) -> [String] {
        var frames: [[UInt8]] = []

        if payload.count <= 7 {
            var frame: [UInt8] = [UInt8(payload.count)]
            frame.append(contentsOf: payload)
            frames.append(frame)
        } else {
            let total = payload.count
            let high = UInt8((total >> 8) & 0x0F)
            let low = UInt8(total & 0xFF)
            var first: [UInt8] = [0x10 | high, low]
            first.append(contentsOf: payload.prefix(6))
            frames.append(first)

            var rest = Array(payload.dropFirst(6))
            var sequence: UInt8 = 1
            while !rest.isEmpty {
                var frame: [UInt8] = [0x20 | sequence]
                frame.append(contentsOf: rest.prefix(7))
                frames.append(frame)
                rest = Array(rest.dropFirst(7))
                sequence = (sequence + 1) & 0x0F
            }
        }

        let separator = spaces ? " " : ""
        return frames.map { frame in
            var padded = frame
            while padded.count < 8 { padded.append(0x00) }
            let body = padded.map { String(format: "%02X", $0) }.joined(separator: separator)
            return String(format: "%03X", id) + separator + body
        }
    }
}
