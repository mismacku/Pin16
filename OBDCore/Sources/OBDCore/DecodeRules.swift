import Foundation

/// One live-data block to read: a service byte and a block identifier, e.g. `21 01`.
public struct Poll: Hashable, Sendable {
    public let service: UInt8
    public let id: UInt8

    public init(service: UInt8, id: UInt8) {
        self.service = service
        self.id = id
    }

    /// Parses "21:C1", "21C1" or "06:21" (lower or upper case).
    public init?(key: String) {
        let text = key.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ":", with: "")
            .uppercased()
        guard text.count == 4,
              let service = UInt8(text.prefix(2), radix: 16),
              let id = UInt8(text.suffix(2), radix: 16) else { return nil }
        self.service = service
        self.id = id
    }

    /// The stable name used by the rules file, e.g. "21C1".
    public var key: String { String(format: "%02X%02X", service, id) }

    /// The bytes to send, e.g. `[0x21, 0xC1]`.
    public var request: [UInt8] { [service, id] }
}

/// Decodes one number out of a block's reply bytes.
///
/// The keys are those of the bundled `rules.json`. `byte_offset` counts from the start
/// of the reply data, which begins with the echoed block id (offset 0).
///
/// A field with a `mask` is a flag sharing its byte with others: its value is 1 while
/// any of the masked bits is set and 0 while none is, before `scale` and `add`.
public struct Field: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    public var poll: String
    public var byteOffset: Int
    public var width: Int?
    public var bigEndian: Bool?
    public var scale: Double?
    public var add: Double?
    public var unit: String?
    public var note: String?
    public var isSigned: Bool?
    public var isOptional: Bool?
    /// The bits of the raw number that make this flag, such as 32 for 0x20. Absent for
    /// a field that is the whole number.
    public var mask: UInt64?

    enum CodingKeys: String, CodingKey {
        case name
        case poll
        case byteOffset = "byte_offset"
        case width
        case bigEndian = "big_endian"
        case scale
        case add
        case unit
        case note
        case isSigned = "signed"
        case isOptional = "optional"
        case mask
    }

    public var id: String { name }

    public init(name: String, poll: String, byteOffset: Int, width: Int? = nil,
                bigEndian: Bool? = nil, scale: Double? = nil, add: Double? = nil,
                unit: String? = nil, note: String? = nil, isSigned: Bool? = nil,
                isOptional: Bool? = nil, mask: UInt64? = nil) {
        self.name = name
        self.poll = poll
        self.byteOffset = byteOffset
        self.width = width
        self.bigEndian = bigEndian
        self.scale = scale
        self.add = add
        self.unit = unit
        self.note = note
        self.isSigned = isSigned
        self.isOptional = isOptional
        self.mask = mask
    }

    /// Pulls the field's value out of one block reply: `raw * scale + add`, where for a
    /// field with a `mask` the raw number is first made 1 or 0 by whether any masked bit
    /// is set. Returns nil when the reply is too short to hold the field.
    public func extract(_ reply: [UInt8]) -> Double? {
        var w = width ?? 1
        if w == 0 { w = 1 }
        guard w >= 1, w <= 8, byteOffset >= 0, byteOffset + w <= reply.count else { return nil }

        let bytes = reply[byteOffset..<(byteOffset + w)]
        var raw: UInt64 = 0
        if bigEndian ?? false {
            for byte in bytes { raw = (raw << 8) | UInt64(byte) }
        } else {
            for byte in bytes.reversed() { raw = (raw << 8) | UInt64(byte) }
        }

        var number = Double(raw)
        if let mask = mask {
            number = raw & mask != 0 ? 1 : 0
        } else if (isSigned ?? false) && w < 8 && (raw >> UInt64(8 * w - 1)) == 1 {
            number -= Double(UInt64(1) << UInt64(8 * w))
        }

        var factor = scale ?? 1
        if factor == 0 { factor = 1 }
        return number * factor + (add ?? 0)
    }
}

/// A decodable field set, loaded from JSON.
public struct Rules: Codable, Equatable, Sendable {
    public var fields: [Field]

    public init(fields: [Field]) {
        self.fields = fields
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(Rules.self, from: data)
    }

    /// The rules file shipped with the app.
    public static func bundled() throws -> Rules {
        guard let url = Bundle.module.url(forResource: "rules", withExtension: "json") else {
            throw OBDError.malformed("rules.json is missing from the bundle")
        }
        return try Rules(data: Data(contentsOf: url))
    }

    /// The blocks the fields need, each once, in first-use order.
    public var polls: [Poll] {
        var seen = Set<Poll>()
        var out: [Poll] = []
        for field in fields {
            guard let poll = Poll(key: field.poll), !seen.contains(poll) else { continue }
            seen.insert(poll)
            out.append(poll)
        }
        return out
    }

    /// Decodes every field whose block is present. Keys are field names; values are in
    /// the rules file's own units (metric).
    public func decode(_ blocks: [String: [UInt8]]) -> [String: Double] {
        var out: [String: Double] = [:]
        for field in fields {
            guard let poll = Poll(key: field.poll),
                  let reply = blocks[poll.key],
                  let value = field.extract(reply) else { continue }
            out[field.name] = value
        }
        return out
    }
}
