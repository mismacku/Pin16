import Foundation

/// Finds the single bits in a recording that behave like switches: the way an unknown
/// on/off signal (a 4WD light, a brake switch) is first spotted, by where it sits and
/// not by what it means.
///
/// Every byte of every block is looked at, by its index into `CaptureReadRow.replies`.
/// Most bytes that change are numbers, and their low bits flicker all drive long, so a
/// byte only counts as switch-like when all of these hold over the whole recording:
///
/// * the rules file does not read it. A byte it reads as a number is a known value, and
///   one it reads whole as bits or as a flag is named already. Where it names single
///   bits of a byte by a mask, only those bits are left out, and the byte's other bits
///   are still looked at: flags share bytes;
/// * no more than `maxChangingBits` of its bits ever change;
/// * it does not count: a number drifting passes through three values in a row (0x63,
///   0x64, 0x65) and, stepping from one to the next, changes two or more bits at once
///   as it carries. Flags that share a byte can show three values in a row as well
///   (0, 1, 2, 3 for the two lowest bits), but they change one bit at a time;
///
/// and a bit of it is listed when it changed at least once, no more than `maxChanges`
/// times, and on no more than `maxChangeShare` of the block's reads.
///
/// The first version also wanted a byte to take four values at most. The truck's own
/// four-wheel-drive byte takes six, because three flags share it, and that drive's
/// summary left out the very bits it was made to find.
enum DriveSummarySwitches {

    /// A few flags sharing a byte change by themselves; a number's bits all do. Four
    /// allows for a lever's one-contact-per-position byte.
    static let maxChangingBits = 4
    /// A switch the driver works, the brake say, can change a hundred times in a drive
    /// through town. More than this is a number's bit.
    static let maxChanges = 150
    /// A switch is the same from one read to the next nearly always. A bit that changed
    /// on more than this share of its block's reads is flickering.
    static let maxChangeShare = 1.0 / 3.0
    /// The most distinct values kept for a byte: as many as `maxChangingBits` bits can
    /// make. A byte past this has more bits changing than that in any case.
    static let maxValues = 16
    /// The most bits listed, so the summary stays readable. Where more qualify, those
    /// that changed least are kept, as the clearest switches.
    static let limit = 40
    /// The most bytes of a reply looked at. Toyota's blocks are well under this.
    static let maxBytes = 64

    /// Per byte, what the scan has seen.
    private struct ByteTrack {
        var first: UInt8 = 0
        var current: UInt8 = 0
        var since: Double = 0
        var seen = false
        var values: [UInt8] = []
        var tooMany = false
        /// Steps of exactly one count that changed two or more bits: a number carrying.
        var carries = 0
        var changing: UInt8 = 0
        var changes = [Int](repeating: 0, count: 8)
        var firstChange = [Double](repeating: -1, count: 8)
        var onSeconds = [Double](repeating: 0, count: 8)

        mutating func take(_ value: UInt8, at time: Double) {
            guard seen else {
                seen = true
                first = value
                current = value
                since = time
                values = [value]
                return
            }
            guard value != current else { return }
            close(at: time)
            let flipped = value ^ current
            for bit in 0..<8 where flipped & (1 << bit) != 0 {
                changes[bit] += 1
                if firstChange[bit] < 0 {
                    firstChange[bit] = time
                }
            }
            changing |= value ^ first
            if abs(Int(value) - Int(current)) == 1 && flipped.nonzeroBitCount >= 2 {
                carries += 1
            }
            if !tooMany && !values.contains(value) {
                values.append(value)
                if values.count > DriveSummarySwitches.maxValues {
                    tooMany = true
                }
            }
            current = value
            since = time
        }

        /// Adds the time the current value has been held up to `time`.
        mutating func close(at time: Double) {
            let held = max(time - since, 0)
            for bit in 0..<8 where current & (1 << bit) != 0 {
                onSeconds[bit] += held
            }
            since = time
        }
    }

    /// The bits the rules file reads, by block key and byte: every bit of a byte it
    /// reads as a number, as bits or as a flag, and the masked bits alone of a byte it
    /// reads by mask.
    static func readBits(of rules: Rules) -> [String: [Int: UInt8]] {
        var out: [String: [Int: UInt8]] = [:]
        for field in rules.fields {
            guard let key = Poll(key: field.poll)?.key else { continue }
            var width = field.width ?? 1
            if width == 0 { width = 1 }
            for place in 0..<max(width, 1) {
                let offset = (field.bigEndian ?? false) ? field.byteOffset + width - 1 - place : field.byteOffset + place
                var bits: UInt8 = 0xFF
                if let mask = field.mask {
                    bits = UInt8((mask >> UInt64(8 * place)) & 0xFF)
                }
                out[key, default: [:]][offset, default: 0] |= bits
            }
        }
        return out
    }

    /// The switch-like bits of a recording, ordered by block (in the recording's column
    /// order), byte and mask. `reads` gives each block's fresh reads (see `FreshReads`).
    static func scan(_ reading: CaptureReading, rules: Rules, reads: [String: Int]) -> [DriveSummary.SwitchBit] {
        let rows = reading.rows
        guard let end = rows.last?.elapsed else { return [] }
        let read = readBits(of: rules)

        var found: [(order: Int, bit: DriveSummary.SwitchBit)] = []
        for (blockIndex, key) in reading.blocks.enumerated() {
            var tracks = [ByteTrack](repeating: ByteTrack(), count: maxBytes)
            var width = 0
            // Only the bits the rules do not read are followed, so a named flag that
            // changes often neither hides the unnamed ones beside it nor is taken, with
            // them, for a number.
            let named = read[key] ?? [:]
            var unread = [UInt8](repeating: 0xFF, count: maxBytes)
            for (index, bits) in named where index >= 0 && index < maxBytes {
                unread[index] = ~bits
            }
            for row in rows {
                guard let reply = row.replies[key] else { continue }
                let count = min(reply.count, maxBytes)
                width = max(width, count)
                for index in 0..<count where unread[index] != 0 {
                    tracks[index].take(reply[index] & unread[index], at: row.elapsed)
                }
            }
            let blockReads = reads[key] ?? 0
            for index in 0..<width {
                var track = tracks[index]
                let changing = track.changing
                guard track.seen, !track.tooMany,
                      track.values.count >= 2,
                      changing != 0, changing.nonzeroBitCount <= maxChangingBits,
                      !(track.carries > 0 && hasCountingRun(track.values)) else { continue }
                track.close(at: end)
                for bit in 0..<8 where changing & (1 << bit) != 0 {
                    let changes = track.changes[bit]
                    guard changes >= 1, changes <= maxChanges else { continue }
                    if blockReads > 0 && Double(changes) > max(Double(blockReads) * maxChangeShare, 2) {
                        continue
                    }
                    let mask = 1 << bit
                    found.append((blockIndex, DriveSummary.SwitchBit(
                        block: key,
                        byte: index,
                        mask: mask,
                        onAtStart: Int(track.first) & mask != 0,
                        changes: changes,
                        firstChangeAt: DriveSummary.rounded(track.firstChange[bit], 1),
                        secondsOn: DriveSummary.rounded(track.onSeconds[bit], 1),
                        reads: reads[key] ?? 0
                    )))
                }
            }
        }

        var kept = found
        if kept.count > limit {
            kept = Array(kept.sorted { a, b in
                (a.bit.changes, a.order, a.bit.byte, a.bit.mask) < (b.bit.changes, b.order, b.bit.byte, b.bit.mask)
            }.prefix(limit))
        }
        return kept.sorted { a, b in
            (a.order, a.bit.byte, a.bit.mask) < (b.order, b.bit.byte, b.bit.mask)
        }.map(\.bit)
    }

    /// Three values one count apart somewhere among them: 0x63, 0x64, 0x65.
    static func hasCountingRun(_ values: [UInt8]) -> Bool {
        let seen = Set(values)
        return seen.contains { (value: UInt8) -> Bool in
            value <= 253 && seen.contains(value + 1) && seen.contains(value + 2)
        }
    }
}

/// How many fresh reads of each block a recording holds.
///
/// A row carries every block's latest reply, so a block read a moment ago and one read
/// again with the same answer look alike in the CSV. But which block is read when is
/// fixed: a whole pass to a row reads every block for every row, and a paced recording
/// follows `CapturePace`'s cycle exactly, whatever the replies. So the cycle is played
/// again with no truck, and checked against the recording: wherever it says a block was
/// not read, the block's reply must be the row before's. If that holds, the count is
/// exact (reads that went unanswered are left out). If it does not (a row lost, a
/// recording made by a version with another cycle, no sidecar to say how it was made),
/// what is counted instead is the reads that brought a change, and the first: fewer than
/// were made, but never more.
enum FreshReads {

    static func count(_ reading: CaptureReading, rules: Rules) -> [String: Int] {
        let rows = reading.rows
        guard !rows.isEmpty else { return [:] }
        let keys = reading.blocks

        if let meta = reading.meta, meta.pace == nil {
            // A whole pass to a row: every row read every block.
            return counted(keys: keys, rows: rows) { _, _ in true }
        }

        let polls = keys.compactMap { Poll(key: $0) }
        let lead = reading.meta?.pace.flatMap { Poll(key: $0) } ?? CaptureGather.lead(for: polls, rules: rules)
        if polls.count == keys.count, let lead = lead,
           let fresh = schedule(rows: rows.count, polls: polls, lead: lead, rules: rules),
           agrees(fresh, rows: rows, keys: keys) {
            return counted(keys: keys, rows: rows) { index, block in fresh[index].contains(block) }
        }

        // Only the reads that changed something can be told apart.
        return counted(keys: keys, rows: rows) { index, block in
            index == 0 || rows[index].replies[keys[block]] != rows[index - 1].replies[keys[block]]
        }
    }

    /// For each row, the blocks (by column) read fresh for it, as `CapturePace` reads
    /// them. Nil if the pace cannot be set up for these blocks.
    static func schedule(rows count: Int, polls: [Poll], lead: Poll, rules: Rules) -> [Set<Int>]? {
        guard var pace = CapturePace(
            polls: polls, lead: lead,
            quick: rules.polls(for: CapturePace.quickFields),
            steady: rules.polls(for: CapturePace.steadyFields)
        ) else { return nil }
        var column: [Poll: Int] = [:]
        for (index, poll) in polls.enumerated() {
            column[poll] = index
        }
        let now = Date(timeIntervalSinceReferenceDate: 0)
        var out: [Set<Int>] = []
        out.reserveCapacity(count)
        var current = Set<Int>()
        // Each row needs at least one read, so this many reads is always enough.
        var budget = (count + 1) * (polls.count + 12)
        while out.count < count && budget > 0 {
            budget -= 1
            let poll = pace.wanted
            if let index = column[poll] {
                current.insert(index)
            }
            if pace.take([], asked: now, captureStarted: now) != nil {
                out.append(current)
                current = []
            }
        }
        return out.count == count ? out : nil
    }

    /// Whether every block the schedule says was not read holds the row before's reply.
    static func agrees(_ fresh: [Set<Int>], rows: [CaptureReadRow], keys: [String]) -> Bool {
        for index in 1..<max(rows.count, 1) {
            for (block, key) in keys.enumerated() where !fresh[index].contains(block) {
                if rows[index].replies[key] != rows[index - 1].replies[key] {
                    return false
                }
            }
        }
        return true
    }

    private static func counted(keys: [String], rows: [CaptureReadRow],
                                isFresh: (Int, Int) -> Bool) -> [String: Int] {
        var out: [String: Int] = [:]
        for (block, key) in keys.enumerated() {
            var reads = 0
            for index in rows.indices where rows[index].replies[key] != nil && isFresh(index, block) {
                reads += 1
            }
            out[key] = reads
        }
        return out
    }
}
