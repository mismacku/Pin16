import Foundation

/// One diagnostic trouble code, e.g. "P0171".
public struct DTC: Hashable, Identifiable, Sendable {
    public let code: String

    public init(code: String) {
        self.code = code
    }

    public var id: String { code }
}

public enum DTCDecoder {

    /// Turns two bytes into the usual five-character code.
    public static func code(_ high: UInt8, _ low: UInt8) -> String {
        let letters = ["P", "C", "B", "U"]
        let letter = letters[Int(high >> 6)]
        let digits: [UInt8] = [(high >> 4) & 0x03, high & 0x0F, low >> 4, low & 0x0F]
        return letter + digits.map { String($0, radix: 16, uppercase: true) }.joined()
    }

    /// Decodes the reply to service 03, 07 or 0A on CAN. `data` is the reply after the
    /// positive-response byte: a count, then two bytes per code.
    public static func decode(canReply data: [UInt8]) -> [DTC] {
        guard let count = data.first else { return [] }
        var out: [DTC] = []
        var index = 1
        while index + 1 < data.count && out.count < Int(count) {
            let high = data[index]
            let low = data[index + 1]
            index += 2
            if high == 0 && low == 0 { continue }
            out.append(DTC(code: code(high, low)))
        }
        return out
    }
}
