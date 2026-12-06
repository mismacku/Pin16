import Foundation

/// Finds the single bits in a recording that behave like switches: the way an unknown
/// on/off signal (a 4WD light, a brake switch) is first spotted, by where it sits and
/// not by what it means.
///
/// Every byte of every block is looked at, by its index into `CaptureReadRow.replies`.
/// Most bytes that change are numbers, and their low bits flicker all drive long, so a
/// byte only counts as switch-like when all of these hold over the whole recording:
///
/// * no field of the rules file reads it as a number (one it reads as bits or a flag
///   still counts): a known value is not an unknown switch;
/// * it takes no more than `maxDistinctValues` values;
/// * no more than `maxChangingBits` of its bits ever change;
/// * its values are not a run of three or more counts in a row (0x63, 0x64, 0x65),
///   which is a number drifting, not a switch;
///
/// and a bit of it is listed when it changed at least once and no more than
/// `maxChanges` times.
enum DriveSummarySwitches {

    /// A switch byte holds a state or two, perhaps a few flags together; a number
    /// passes through many values.
    static let maxDistinctValues = 4
    /// A few flags sharing a byte can change together; a number's bits all do.
    static let maxChangingBits = 3
    /// A switch the driver works, or a state the truck goes into, changes a few times
    /// a drive; a bit changing more often than this is noise.
    static let maxChanges = 40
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
            if !tooMany && !values.contains(value) {
                values.append(value)
                if values.count > DriveSummarySwitches.maxDistinctValues {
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

    /// The bytes the rules file reads as numbers, by block key.
    static func numericBytes(of rules: Rules) -> [String: Set<Int>] {
        var out: [String: Set<Int>] = [:]
        for field in rules.fields {
            guard let key = Poll(key: field.poll)?.key else { continue }
            if field.unit == "bits" || field.unit == "flag" { continue }
            var width = field.width ?? 1
            if width == 0 { width = 1 }
            for offset in field.byteOffset..<(field.byteOffset + max(width, 1)) {
                out[key, default: []].insert(offset)
            }
        }
        return out
    }

    /// The switch-like bits of a recording, ordered by block (in the recording's column
    /// order), byte and mask. `reads` gives each block's fresh reads (see `FreshReads`).
    static func scan(_ reading: CaptureReading, rules: Rules, reads: [String: Int]) -> [DriveSummary.SwitchBit] {
        let rows = reading.rows
        guard let end = rows.last?.elapsed else { return [] }
        let numeric = numericBytes(of: rules)

        var found: [(order: Int, bit: DriveSummary.SwitchBit)] = []
        for (blockIndex, key) in reading.blocks.enumerated() {
            var tracks = [ByteTrack](repeating: ByteTrack(), count: maxBytes)
            var width = 0
            for row in rows {
                guard let reply = row.replies[key] else { continue }
                let count = min(reply.count, maxBytes)
                width = max(width, count)
                for index in 0..<count {
                    tracks[index].take(reply[index], at: row.elapsed)
                }
            }
            let skip = numeric[key] ?? []
            for index in 0..<width {
                var track = tracks[index]
                guard track.seen, !skip.contains(index), !track.tooMany,
                      track.values.count >= 2,
                      track.changing.nonzeroBitCount <= maxChangingBits,
                      !isCountingRun(track.values) else { continue }
                track.close(at: end)
                for bit in 0..<8 {
                    let changes = track.changes[bit]
                    guard changes >= 1, changes <= maxChanges else { continue }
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

    /// Three or more values one count apart: a number drifting.
    static func isCountingRun(_ values: [UInt8]) -> Bool {
        guard values.count >= 3 else { return false }
        let sorted = values.sorted()
        return zip(sorted, sorted.dropFirst()).allSatisfy { Int($1) - Int($0) == 1 }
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
