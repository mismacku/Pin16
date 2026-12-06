import Foundation
import OBDCore

/// `changes`: each moment a block's reply changed, byte by byte. The raw material for
/// finding on/off signals the rules file does not name yet.
///
/// A paced recording carries a block's last reply in its column until it is read again,
/// so a change is seen in the first row that holds the new reply. A row where the block
/// did not answer is passed over: the reply before it is compared with the one after.
enum ChangesCommand {

    /// The default for `--max-per-byte`: enough to list a switch flipped a few times a
    /// drive, few enough that a byte holding a measured value is cut short.
    static let defaultMaxPerByte = 40

    /// One change of one byte.
    struct Change: Encodable {
        /// Seconds into the recording.
        var at: Double
        var old: String
        var new: String
        /// The bits that differ, as their values in the byte (32 for 0x20).
        var on: [Int]
        var off: [Int]
    }

    /// Every change of one byte, or just their number when there were too many.
    struct ByteChanges: Encodable {
        /// Index into the reply as the recording holds it, counting from 0.
        var byte: Int
        var count: Int
        /// The bits that changed at least once, as one mask.
        var bitsChanged: Int
        var first: Double
        var last: Double
        /// False when `count` is above `--max-per-byte`: `changes` is then empty.
        var listed: Bool
        var changes: [Change]
    }

    struct BlockChanges: Encodable {
        var block: String
        /// Rows in which the block answered.
        var rows: Int
        /// Moments the reply changed length, which no byte comparison covers.
        var lengthChanges: [Double]
        var bytes: [ByteChanges]
    }

    struct Report: Encodable {
        var recording: String
        var seconds: Double
        var maxPerByte: Int
        var blocks: [BlockChanges]
    }

    static func run(_ arguments: [String]) throws {
        let options = try Arguments(arguments, flags: ["--json"], single: ["--block", "--max-per-byte"])
        let csv = try ToolFiles.recording(try options.single("recording"))

        var limit = defaultMaxPerByte
        if let text = options.value("--max-per-byte") {
            guard let number = Int(text), number >= 0 else {
                throw ToolError.usage("--max-per-byte needs a whole number, not \(text)")
            }
            limit = number
        }

        let reading = try CaptureReading.load(csv: csv, sidecar: CaptureWriter.sidecar(of: csv))
        var blocks = reading.blocks
        if let wanted = options.value("--block") {
            guard let key = Poll(key: wanted)?.key else {
                throw ToolError.usage("--block needs a block id such as 2125 or 21:25, not \(wanted)")
            }
            guard blocks.contains(key) else {
                throw ToolError(description: "the recording has no block \(key); it has \(blocks.joined(separator: ", "))")
            }
            blocks = [key]
        }

        let report = Report(
            recording: csv.deletingPathExtension().lastPathComponent,
            seconds: reading.duration,
            maxPerByte: limit,
            blocks: blocks.map { changes(of: $0, in: reading, limit: limit) }
        )
        if options.has("--json") {
            emit(try ToolFiles.json(report))
        } else {
            emit(text(report))
        }
    }

    static func changes(of block: String, in reading: CaptureReading, limit: Int) -> BlockChanges {
        var previous: [UInt8]?
        var rows = 0
        var lengthChanges: [Double] = []
        var found: [Int: [Change]] = [:]
        for row in reading.rows {
            guard let reply = row.replies[block] else { continue }
            rows += 1
            defer { previous = reply }
            guard let before = previous, before != reply else { continue }
            if before.count != reply.count {
                lengthChanges.append(row.elapsed)
            }
            for index in 0..<min(before.count, reply.count) where before[index] != reply[index] {
                let flipped = before[index] ^ reply[index]
                let bits = (0..<8).map { UInt8(1) << UInt8($0) }.filter { flipped & $0 != 0 }
                found[index, default: []].append(Change(
                    at: rounded(row.elapsed),
                    old: hex(before[index]),
                    new: hex(reply[index]),
                    on: bits.filter { reply[index] & $0 != 0 }.map(Int.init),
                    off: bits.filter { before[index] & $0 != 0 }.map(Int.init)
                ))
            }
        }
        let bytes = found.keys.sorted().map { index -> ByteChanges in
            let list = found[index] ?? []
            let mask = list.reduce(0) { $0 | $1.on.reduce(0, |) | $1.off.reduce(0, |) }
            let listed = list.count <= limit
            return ByteChanges(
                byte: index, count: list.count, bitsChanged: mask,
                first: list.first?.at ?? 0, last: list.last?.at ?? 0,
                listed: listed, changes: listed ? list : []
            )
        }
        return BlockChanges(block: block, rows: rows, lengthChanges: lengthChanges.map(rounded), bytes: bytes)
    }

    static func hex(_ byte: UInt8) -> String {
        String(format: "%02x", byte)
    }

    static func rounded(_ seconds: Double) -> Double {
        (seconds * 1000).rounded() / 1000
    }

    /// The report for reading in a terminal.
    static func text(_ report: Report) -> String {
        var lines = ["\(report.recording): \(String(format: "%.1f", report.seconds)) s"]
        for block in report.blocks {
            lines.append("")
            lines.append("block \(block.block): \(block.rows) rows with a reply")
            for at in block.lengthChanges {
                lines.append(String(format: "  %9.3f s  reply changed length", at))
            }
            if block.bytes.isEmpty {
                lines.append("  no byte changed")
            }
            for byte in block.bytes {
                if !byte.listed {
                    lines.append(String(format: "  byte %2d: changed %d times (bits 0x%02x), from %.3f s to %.3f s",
                                        byte.byte, byte.count, byte.bitsChanged, byte.first, byte.last))
                    continue
                }
                for change in byte.changes {
                    var line = String(format: "  %9.3f s  byte %2d  ", change.at, byte.byte)
                        + change.old + " -> " + change.new
                    if !change.on.isEmpty {
                        line += "  on " + change.on.map { String(format: "0x%02x", $0) }.joined(separator: ",")
                    }
                    if !change.off.isEmpty {
                        line += "  off " + change.off.map { String(format: "0x%02x", $0) }.joined(separator: ",")
                    }
                    lines.append(line)
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
