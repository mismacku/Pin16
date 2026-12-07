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
/// The engine computer starts its counts again at 0 only at key-on, which ends a
/// recording, so within one a count can only rise. A read lower than the one before is
/// a reply that cannot be trusted: it is passed over, and a rise back to the count before
/// it is not new misfires.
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

    /// One fresh read of a count.
    struct Read: Equatable {
        /// The row that holds it, and that row's time into the recording.
        var row: Int
        var time: Double
        var count: Int
        /// The ten-drive average read in the same reply, if the rules read it.
        var average: Int?
    }

    /// One rise of a count, between the trusted read before it and the read that showed it.
    struct Rise: Equatable {
        var count: Int
        var sinceRow: Int
        var row: Int
        var since: Double
        var seconds: Double
    }

    /// One count followed through a recording.
    struct Counter: Equatable {
        var atStart: Int
        /// The count on the last read that can be trusted.
        var atEnd: Int
        /// The ten-drive average in that same read.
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
            (a.rise.row, a.rise.sinceRow) < (b.rise.row, b.rise.sinceRow)
        }
        for rise in counters[0]?.rises ?? [] {
            var left = rise.count
            for index in seen.indices where left > 0 && seen[index].left > 0 {
                let other = seen[index].rise
                // Rows, not times: two rows can carry the same time, and the misfire
                // came after the row before each rise and by the row that showed it.
                guard other.sinceRow < rise.row && rise.sinceRow < other.row else { continue }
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

        // Without a read of the all-cylinder block, the cylinders' counts add up to it.
        let total = counters[0]
        let atStart = total?.atStart ?? cylinders.reduce(0) { (sum: Int, cylinder: DriveSummary.Misfires.Cylinder) -> Int in sum + cylinder.atStart }
        let atEnd = total?.atEnd ?? cylinders.reduce(0) { (sum: Int, cylinder: DriveSummary.Misfires.Cylinder) -> Int in sum + cylinder.atEnd }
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
            out.append(Read(row: index, time: row.elapsed, count: value, average: mean))
        }
        return out
    }

    /// A count followed read by read, nil without any read. A fall is passed over, and
    /// a rise is counted from the last trusted read.
    static func follow(_ reads: [Read]) -> Counter? {
        guard let first = reads.first else { return nil }
        var counter = Counter(atStart: first.count, atEnd: first.count, average: first.average, rises: [])
        var trusted = first
        for read in reads.dropFirst() {
            guard read.count >= counter.atEnd else { continue }
            if read.count > counter.atEnd {
                counter.rises.append(Rise(count: read.count - counter.atEnd, sinceRow: trusted.row, row: read.row,
                                          since: trusted.time, seconds: read.time))
                counter.atEnd = read.count
            }
            counter.average = read.average
            trusted = read
        }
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
