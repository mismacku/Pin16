import Foundation

/// Works out what the misfire monitor counted over a recording (`DriveSummary.Misfires`)
/// from its blocks: `06 A1` for all cylinders and `06 A2` to `06 A7` for cylinders 1 to
/// 6, as `StandardFields.misfires` decodes them.
///
/// In a recording of many blocks each of these is read only every few seconds, and its
/// reply is carried in the rows between. So only the rows that hold a fresh read of a
/// block are looked at (see `FreshRows`), and a rise is placed between the read that
/// showed it and the read before.
///
/// The engine computer starts its counts again at 0 at each key-on. That usually ends a
/// recording, but not always: the link gives up only after 20 unanswered reads, five to
/// nine seconds, so a stall and restart, or the key turned off and on again, can stay
/// inside one. So a read lower than the last trusted one is taken as a restart only when
/// the next fresh read confirms it (see `follow`); a lone low read is a reply that cannot
/// be trusted, and is passed over, and a rise back to the count before it is not new
/// misfires.
enum DriveSummaryMisfires {

    /// What the truck was doing at each row of the recording, one value a row, as the
    /// summary carries it and in the rules file's units. Nil where there is none.
    struct Conditions {
        /// The truck's speed, in the unit the rules file gives it.
        var speed: [Double?]
        var rpm: [Double?]
        /// Calculated load, percent.
        var load: [Double?]
        /// The commanded gear, nil where the engine was not running.
        var gear: [Int?]
        /// Estimated boost, kPa above barometric, nil where the summary takes none.
        var boost: [Double?]

        init(speed: [Double?] = [], rpm: [Double?] = [], load: [Double?] = [],
             gear: [Int?] = [], boost: [Double?] = []) {
            self.speed = speed
            self.rpm = rpm
            self.load = load
            self.gear = gear
            self.boost = boost
        }
    }

    /// Where a read comes in the order the reads were made: its row, and within the row
    /// its block's column. Within a row the order matters only where a row holds more
    /// than one of the monitor's reads: a whole pass, and the first row of a paced
    /// recording, both of which read the blocks in column order. A paced row after the
    /// first holds one read besides the lead block's, and the lead is never one of these.
    struct Place: Comparable, Equatable {
        var row: Int
        var column: Int

        static func < (a: Place, b: Place) -> Bool {
            (a.row, a.column) < (b.row, b.column)
        }
    }

    /// One fresh read of a count.
    struct Read: Equatable {
        /// The row that holds it, and that row's time into the recording.
        var row: Int
        var time: Double
        var count: Int
        /// The ten-drive average read in the same reply, if the rules read it.
        var average: Int?
        /// The block's column in the recording.
        var column: Int = 0

        var place: Place { Place(row: row, column: column) }
    }

    /// One rise of a count, between the trusted read before it and the read that showed it.
    struct Rise: Equatable {
        var count: Int
        var sinceRow: Int
        var row: Int
        var since: Double
        var seconds: Double
        /// The two reads' places: the misfires came after the first and by the second.
        var from: Place
        var to: Place
    }

    /// One count followed through a recording.
    struct Counter: Equatable {
        var atStart: Int
        /// Everything counted: the count on the last read that can be trusted, plus what
        /// had been counted before each restart of the count within the recording.
        var atEnd: Int
        /// The ten-drive average in the last read that can be trusted.
        var average: Int?
        var rises: [Rise]
    }

    /// The field names of one count, index 0 for all cylinders and 1 to 6 for each.
    static func names(_ index: Int) -> (count: String, average: String) {
        index == 0 ? ("misfires", "misfires_avg") : ("misfires_cyl\(index)", "misfires_avg_cyl\(index)")
    }

    /// The counts, or nil when the recording holds no read of any of the monitor's blocks.
    static func misfires(in reading: CaptureReading, rules: Rules, conditions: Conditions) -> DriveSummary.Misfires? {
        // A name the rules file has twice is read as its first, as `Rules.addingStandardFields` keeps it.
        var fields: [String: Field] = [:]
        for field in rules.fields where fields[field.name] == nil {
            fields[field.name] = field
        }
        let counts = (0...6).map { (index: Int) -> (count: Field?, average: Field?) in
            (fields[names(index).count], fields[names(index).average])
        }
        let read = Set(reading.blocks)
        let anyRead = counts.contains { (pair: (count: Field?, average: Field?)) -> Bool in
            guard let key = pair.count.flatMap({ (field: Field) -> String? in Poll(key: field.poll)?.key }) else { return false }
            return read.contains(key)
        }
        guard anyRead, !reading.rows.isEmpty else { return nil }

        let fresh = FreshRows(reading, rules: rules)
        let counters = counts.map { (pair: (count: Field?, average: Field?)) -> Counter? in
            guard let count = pair.count else { return nil }
            return follow(reads(of: count, average: pair.average, in: reading, fresh: fresh))
        }
        let cylinders = (1...6).compactMap { (number: Int) -> DriveSummary.Misfires.Cylinder? in
            guard let counter = counters[number] else { return nil }
            return DriveSummary.Misfires.Cylinder(number: number, atStart: counter.atStart, atEnd: counter.atEnd,
                                                  tenDriveAverage: counter.average)
        }
        guard counters[0] != nil || !cylinders.isEmpty else { return nil }

        let window = Window(conditions: conditions, speedUnit: fields["speed"]?.unit)
        var added: [DriveSummary.Misfires.Added] = []
        var seen: [(rise: Rise, left: Int)] = []
        for number in 1...6 {
            for rise in counters[number]?.rises ?? [] {
                added.append(window.added(cylinder: number, count: rise.count, rise: rise))
                seen.append((rise, rise.count))
            }
        }
        // A rise of the all-cylinder count is the cylinders' rises over the same stretch.
        // What none of them accounts for is listed under cylinder 0. The cylinders' rises
        // are taken earliest-ending first, because one that ends later may still be
        // needed for a later rise of the total.
        seen.sort { (a: (rise: Rise, left: Int), b: (rise: Rise, left: Int)) -> Bool in
            (a.rise.to, a.rise.from) < (b.rise.to, b.rise.from)
        }
        for rise in counters[0]?.rises ?? [] {
            var left = rise.count
            for index in seen.indices where left > 0 && seen[index].left > 0 {
                let other = seen[index].rise
                // Each rise's misfires came after one read and by the next, so two rises
                // can share misfires when those stretches overlap. They are compared by
                // the reads' places, not their times: two rows can carry the same time,
                // and in a whole pass the all-cylinder block is read before the
                // cylinders' in the same row, so a misfire between the two reads shows
                // in the cylinder's count a row before it shows in the total's.
                guard other.from < rise.to && rise.from < other.to else { continue }
                let taken = min(left, seen[index].left)
                seen[index].left -= taken
                left -= taken
            }
            if left > 0 {
                added.append(window.added(cylinder: 0, count: left, rise: rise))
            }
        }
        added.sort { (a: DriveSummary.Misfires.Added, b: DriveSummary.Misfires.Added) -> Bool in
            (a.seconds, a.since, a.cylinder) < (b.seconds, b.since, b.cylinder)
        }

        // The all-cylinder block and the cylinders' are read at different moments, many
        // seconds apart in a recording of many blocks, so near either end one can have
        // seen a misfire the other has not. What has been counted only adds up, so every
        // read is a floor for what had been counted by the recording's end, and a ceiling
        // for what had been counted before it began: the total is the higher of the two at
        // the end and the lower at the start. The cylinders' starts are a ceiling for all
        // of them only when all six were read. So the card, the page's sentence and table
        // and the comparison with earlier drives never say less than the cylinders show.
        let total = counters[0]
        let cylinderStart = cylinders.reduce(0) { (sum: Int, cylinder: DriveSummary.Misfires.Cylinder) -> Int in sum + cylinder.atStart }
        let cylinderEnd = cylinders.reduce(0) { (sum: Int, cylinder: DriveSummary.Misfires.Cylinder) -> Int in sum + cylinder.atEnd }
        var atStart = cylinderStart
        var atEnd = cylinderEnd
        if let total = total {
            atStart = cylinders.count == 6 ? min(total.atStart, cylinderStart) : total.atStart
            atEnd = max(total.atEnd, cylinderEnd)
        }
        return DriveSummary.Misfires(atStart: atStart, atEnd: atEnd, tenDriveAverage: total?.average,
                                     cylinders: cylinders, added: added)
    }

    /// The fresh reads of one count that have a value, in order.
    static func reads(of count: Field, average: Field?, in reading: CaptureReading, fresh: FreshRows) -> [Read] {
        guard let key = Poll(key: count.poll)?.key, let column = reading.blocks.firstIndex(of: key) else { return [] }
        let averageKey = average.flatMap { (field: Field) -> String? in Poll(key: field.poll)?.key }
        var out: [Read] = []
        for (index, row) in reading.rows.enumerated() where fresh.isFresh(row: index, column: column) {
            guard let reply = row.replies[key], let value = count.extract(reply).flatMap(whole) else { continue }
            var mean: Int?
            if let average = average, let averageKey = averageKey, let other = row.replies[averageKey] {
                mean = average.extract(other).flatMap(whole)
            }
            out.append(Read(row: index, time: row.elapsed, count: value, average: mean, column: column))
        }
        return out
    }

    /// A count followed read by read, nil without any read. A rise is counted from the
    /// last trusted read.
    ///
    /// A read below the last trusted one is held back. If the next fresh read is below
    /// the last trusted one too, and not below the held one, the count was started again
    /// (a stall and restart, or the key turned off and on): what had been counted is
    /// kept, the held read is the new count's first, and its value, if above 0, is added
    /// in the stretch from the last trusted read to it. Otherwise the held read was a
    /// reply that cannot be trusted, and is passed over.
    static func follow(_ reads: [Read]) -> Counter? {
        guard let first = reads.first else { return nil }
        var counter = Counter(atStart: first.count, atEnd: first.count, average: first.average, rises: [])
        // What had been counted before the latest restart, and the count since.
        var before = 0
        var count = first.count
        var trusted = first
        var held: Read?
        func rise(by amount: Int, to read: Read) {
            counter.rises.append(Rise(count: amount, sinceRow: trusted.row, row: read.row, since: trusted.time,
                                      seconds: read.time, from: trusted.place, to: read.place))
        }
        for read in reads.dropFirst() {
            if read.count < count {
                guard let low = held, read.count >= low.count else {
                    // A first low read, or one lower still than the read held back:
                    // this one waits for the next to confirm it.
                    held = read
                    continue
                }
                before += count
                if low.count > 0 {
                    rise(by: low.count, to: low)
                }
                count = low.count
                trusted = low
            }
            held = nil
            if read.count > count {
                rise(by: read.count - count, to: read)
                count = read.count
            }
            counter.average = read.average
            trusted = read
        }
        counter.atEnd = before + count
        return counter
    }

    /// A count as a whole number, or nil if it is not one a reply could hold.
    private static func whole(_ value: Double) -> Int? {
        guard value.isFinite, value >= 0, value < Double(Int32.max) else { return nil }
        return Int(value.rounded())
    }

    /// What the truck was doing between two reads, from `Conditions`.
    struct Window {
        var conditions: Conditions
        var speedUnit: String?

        /// A rise as the summary keeps it, in imperial and rounded as the rest of it is.
        func added(cylinder: Int, count: Int, rise: Rise) -> DriveSummary.Misfires.Added {
            var out = DriveSummary.Misfires.Added(
                cylinder: cylinder, count: count,
                seconds: DriveSummary.rounded(rise.seconds, 1), since: DriveSummary.rounded(rise.since, 1)
            )
            // The rows from the read before to the read that showed the rise: each row's
            // values hold until the next row, so these cover the whole stretch between.
            let rows = max(rise.sinceRow, 0)...max(rise.row, rise.sinceRow, 0)
            let speeds = values(conditions.speed, rows)
            if let low = speeds.min(), let high = speeds.max() {
                let slowest = ImperialUnits.convert(low, unit: speedUnit)
                let fastest = ImperialUnits.convert(high, unit: speedUnit)
                // Only a speed the summary can put in mph, as everywhere else in it.
                if fastest.unit == "mph" {
                    out.mphLowest = DriveSummary.rounded(slowest.value, 1)
                    out.mphHighest = DriveSummary.rounded(fastest.value, 1)
                }
            }
            let rpms = values(conditions.rpm, rows)
            out.rpmLowest = rpms.min().map { (rpm: Double) -> Double in DriveSummary.rounded(rpm, 0) }
            out.rpmHighest = rpms.max().map { (rpm: Double) -> Double in DriveSummary.rounded(rpm, 0) }
            out.loadHighest = values(conditions.load, rows).max().map { (load: Double) -> Double in DriveSummary.rounded(load, 1) }
            out.boostHighestPsi = values(conditions.boost, rows).max().map { (boost: Double) -> Double in
                DriveSummary.rounded(ImperialUnits.convert(boost, unit: BoostEstimate.field.unit).value, 1)
            }
            for index in rows where index < conditions.gear.count {
                if let gear = conditions.gear[index], gear >= 1, !out.gears.contains(gear) {
                    out.gears.append(gear)
                }
            }
            return out
        }

        private func values(_ series: [Double?], _ rows: ClosedRange<Int>) -> [Double] {
            rows.compactMap { (index: Int) -> Double? in
                guard index < series.count, let value = series[index], value.isFinite else { return nil }
                return value
            }
        }
    }

    /// Which rows of a recording hold a fresh read of each block, found the way
    /// `FreshReads` counts them: every row when each row was a whole pass; the rows
    /// `CapturePace`'s cycle, played again, says, when the recording agrees with it
    /// (`FreshReads.schedule` and `FreshReads.agrees`); and otherwise the first row and
    /// the rows where the block's reply changed, which finds fewer reads than were made
    /// but never more, so a rise is placed in a stretch that is too long rather than
    /// too short.
    struct FreshRows {
        private enum Kind {
            case every
            case scheduled([Set<Int>])
            case changes
        }

        private let kind: Kind
        private let rows: [CaptureReadRow]
        private let keys: [String]

        /// True when the reads are known exactly, false when only the changes are.
        var isExact: Bool {
            if case .changes = kind { return false }
            return true
        }

        init(_ reading: CaptureReading, rules: Rules) {
            rows = reading.rows
            keys = reading.blocks
            if let meta = reading.meta, meta.pace == nil {
                kind = .every
                return
            }
            let polls = keys.compactMap { (key: String) -> Poll? in Poll(key: key) }
            let lead = reading.meta?.pace.flatMap { (key: String) -> Poll? in Poll(key: key) }
                ?? CaptureGather.lead(for: polls, rules: rules)
            if !rows.isEmpty, polls.count == keys.count, let lead = lead,
               let fresh = FreshReads.schedule(rows: rows.count, polls: polls, lead: lead, rules: rules),
               FreshReads.agrees(fresh, rows: rows, keys: keys) {
                kind = .scheduled(fresh)
            } else {
                kind = .changes
            }
        }

        func isFresh(row index: Int, column: Int) -> Bool {
            guard index >= 0, index < rows.count, column >= 0, column < keys.count else { return false }
            switch kind {
            case .every:
                return true
            case .scheduled(let fresh):
                return fresh[index].contains(column)
            case .changes:
                let key = keys[column]
                return index == 0 || rows[index].replies[key] != rows[index - 1].replies[key]
            }
        }
    }
}

extension DriveSummary {

    /// The misfire monitor's blocks, as a recording's columns name them.
    static let misfireBlocks: Set<String> = Set(StandardFields.misfires.compactMap { (field: Field) -> String? in
        Poll(key: field.poll)?.key
    })

    /// True for a summary saved before misfires were kept, of a recording that read the
    /// misfire monitor's blocks: its misfires can be filled in from the recording (see
    /// `fillingInMisfires`). The version was not raised for them, because that would make
    /// every saved summary again, and a saved one was made with the owner's own pedal
    /// readings and fuel correction.
    public var lacksMisfires: Bool {
        misfires == nil && blocks.contains { (block: String) -> Bool in Self.misfireBlocks.contains(block) }
    }

    /// This summary with its misfires worked out from the recording and everything else
    /// as it is. They are taken from a summary made again with this one's own pedal
    /// readings and fuel correction, so nothing in them rests on other settings.
    public func fillingInMisfires(from reading: CaptureReading, rules: Rules) -> DriveSummary {
        let inputs = Inputs(name: name, pedal: PedalRange(released: pedalReleased, floored: pedalFloored),
                            fuelCorrection: fuelCorrection)
        var out = self
        out.misfires = DriveSummary.make(reading: reading, rules: rules, inputs: inputs).misfires
        return out
    }

    /// The same, from the recording at `csv` and its sidecar.
    public func fillingInMisfires(csv: URL, rules: Rules) throws -> DriveSummary {
        let reading = try CaptureReading.load(csv: csv, sidecar: CaptureWriter.sidecar(of: csv))
        return fillingInMisfires(from: reading, rules: rules)
    }
}
