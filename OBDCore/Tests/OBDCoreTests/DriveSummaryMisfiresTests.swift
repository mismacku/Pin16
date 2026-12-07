import XCTest
@testable import OBDCore

final class DriveSummaryMisfiresTests: XCTestCase {

    private var rules: Rules!

    override func setUpWithError() throws {
        rules = try Rules.bundled().addingStandardFields()
    }

    // MARK: Made-up recordings

    /// The misfire monitor's blocks: all cylinders, then cylinders 1 to 6.
    private static let monitor = ["06A1", "06A2", "06A3", "06A4", "06A5", "06A6", "06A7"]

    /// A misfire block's reply in the truck's layout: two Mode 06 records of 9 bytes, test
    /// `0B` (the ten-drive average) and then test `0C` (this driving cycle's count), each
    /// with the monitor id, the test id and scaling id `24`, its value, and limits 0 and
    /// 0xFFFF. For cylinder 3 with a count of 2: `a40b2400000000ffff` `a40c2400020000ffff`.
    static func reply(_ block: String, count: Int, average: Int = 0) -> [UInt8] {
        let id = UInt8(block.suffix(2), radix: 16) ?? 0
        return [id, 0x0B, 0x24, UInt8(average >> 8), UInt8(average & 0xFF), 0, 0, 0xFF, 0xFF,
                id, 0x0C, 0x24, UInt8(count >> 8), UInt8(count & 0xFF), 0, 0, 0xFF, 0xFF]
    }

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// One row written by hand: its time, the values put in the engine and transmission
    /// blocks, and each misfire block's count, nil for one that did not answer.
    private struct MadeRow {
        var t: Double
        var counts: [String: Int?]
        var values: [String: Double] = [:]
    }

    /// A recording where every row read every block (a sidecar with no pace), with the
    /// demo's engine and transmission replies and the given misfire blocks. A block with
    /// no count in a row is the row before's.
    private func wholePass(_ rows: [MadeRow], monitor: [String] = DriveSummaryMisfiresTests.monitor,
                           averages: [String: Int] = [:], extra: [String: (Double) -> [UInt8]] = [:]) throws -> CaptureReading {
        let base = ["2101", "2185", "0133"]
        let blocks = base + monitor + extra.keys.sorted()
        var text = "time,elapsed_s," + blocks.joined(separator: ",") + "\n"
        var last: [String: Int?] = [:]
        for row in rows {
            var cells = ["2026-12-05T10:00:00.000000-07:00", String(format: "%.3f", row.t)]
            for key in base {
                let hex = DemoAdapter.capturedBlocks[key] ?? DemoAdapter.capturedPIDs[key] ?? ""
                var reply = DemoAdapter.bytes(fromHex: hex) ?? []
                for field in rules.fields where Poll(key: field.poll)?.key == key {
                    if let value = row.values[field.name] {
                        field.put(value, into: &reply)
                    }
                }
                cells.append(Self.hex(reply))
            }
            for key in monitor {
                let count: Int? = row.counts.keys.contains(key) ? (row.counts[key] ?? nil) : (last[key] ?? 0)
                last[key] = count
                cells.append(count.map { Self.hex(Self.reply(key, count: $0, average: averages[key] ?? 0)) } ?? "ERR")
            }
            for key in extra.keys.sorted() {
                cells.append(Self.hex(extra[key]?(row.t) ?? []))
            }
            text += cells.joined(separator: ",") + "\n"
        }
        let polls = blocks.compactMap { Poll(key: $0) }
        let run = CaptureRun(polls: polls, listName: "test", tx: 0x7E0, rx: 0x7E8, out: "test.csv", madeBy: "test")
        var meta = CaptureMeta(run: run, polls: polls, started: "2026-12-05T10:00:00.000000-07:00", pace: nil)
        meta.finished = "2026-12-05T10:10:00.000000-07:00"
        return try CaptureReading(csv: text, sidecar: try meta.encoded())
    }

    private func summary(_ reading: CaptureReading) -> DriveSummary {
        DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "test"))
    }

    private func cruise(rpm: Double, kmh: Double, gear: Double) -> [String: Double] {
        ["rpm": rpm, "speed": kmh, "maf": 20, "iat": 20, "coolant": 90, "throttle": 20, "load": 30,
         "gear_commanded": gear, StandardFields.barometer.name: 81]
    }

    /// The demo drive recorded at the engine block's pace as the app records it, with the
    /// misfire monitor's blocks as well, their counts from `count(block, seconds)`. Also
    /// gives, for each misfire block, the rows that hold a fresh read of it and the count
    /// each read: what the summary should find without being told.
    private func paced(seconds: Double, count: (String, Double) -> Int)
        throws -> (reading: CaptureReading, fresh: [String: [(row: Int, count: Int)]]) {
        let polls = CaptureGroups.polls(for: CaptureGroups.standard.union(["misfire-monitor"]))
        let lead = CaptureGather.lead(for: polls, rules: rules)
        var gather = CaptureGather(polls: polls, lead: lead, rules: rules)
        let started = Date(timeIntervalSince1970: 1_796_000_000)
        let zone = TimeZone(secondsFromGMT: 0) ?? .current
        let readsPerSecond = 14.0

        var text = CaptureFormat.header(polls: polls)
        var pending: [(key: String, count: Int)] = []
        var fresh: [String: [(row: Int, count: Int)]] = [:]
        var rows = 0
        for read in 0..<Int(seconds * readsPerSecond) {
            let elapsed = Double(read) / readsPerSecond
            let poll = gather.wanted
            var reply: [UInt8]?
            if Self.monitor.contains(poll.key) {
                let value = count(poll.key, elapsed)
                reply = Self.reply(poll.key, count: value)
                pending.append((poll.key, value))
            } else {
                reply = DemoDrive.blocks(at: elapsed, rules: rules)[poll.key]
                    ?? (DemoAdapter.capturedBlocks[poll.key] ?? DemoAdapter.capturedPIDs[poll.key])
                        .flatMap { DemoAdapter.bytes(fromHex: $0) }
            }
            if let row = gather.take(reply, asked: started.addingTimeInterval(elapsed), captureStarted: started) {
                text += CaptureFormat.line(row, polls: polls, timeZone: zone)
                for read in pending {
                    fresh[read.key, default: []].append((rows, read.count))
                }
                pending = []
                rows += 1
            }
        }
        let run = CaptureRun(polls: polls, listName: "test", tx: 0x7E0, rx: 0x7E8, out: "test.csv", madeBy: "test")
        var meta = CaptureMeta(run: run, polls: polls, started: CaptureFormat.timestamp(started, timeZone: zone), pace: lead)
        meta.finished = CaptureFormat.timestamp(started.addingTimeInterval(seconds), timeZone: zone)
        return (try CaptureReading(csv: text, sidecar: try meta.encoded()), fresh)
    }

    /// Where a block's count first reached `count`, and the fresh read before: the rows.
    private func window(_ reads: [(row: Int, count: Int)]?, reaching count: Int) -> (since: Int, row: Int)? {
        guard let reads = reads, let index = reads.firstIndex(where: { $0.count >= count }), index > 0 else { return nil }
        return (reads[index - 1].row, reads[index].row)
    }

    // MARK: Counts

    func testACountAboveZeroOnTheFirstReadWasCountedBeforeTheRecordingBegan() throws {
        let counts: [String: Int?] = ["06A1": 4, "06A3": 3, "06A5": 1]
        let made = (0..<20).map { MadeRow(t: Double($0) * 0.5, counts: $0 == 0 ? counts : [:], values: cruise(rpm: 2000, kmh: 60, gear: 4)) }
        let misfires = try XCTUnwrap(summary(try wholePass(made, averages: ["06A1": 2, "06A3": 1])).misfires)
        XCTAssertEqual(misfires.atStart, 4)
        XCTAssertEqual(misfires.atEnd, 4)
        XCTAssertEqual(misfires.during, 0)
        XCTAssertEqual(misfires.tenDriveAverage, 2)
        XCTAssertEqual(misfires.cylinders.map(\.number), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(misfires.cylinders.map(\.atStart), [0, 3, 0, 1, 0, 0])
        XCTAssertEqual(misfires.cylinders.map(\.atEnd), [0, 3, 0, 1, 0, 0])
        XCTAssertEqual(misfires.cylinders.map(\.tenDriveAverage), [0, 1, 0, 0, 0, 0])
        XCTAssertTrue(misfires.added.isEmpty)
    }

    func testRisesOnTwoCylindersComeWithTheStretchBetweenTheirReads() throws {
        // Cylinder 2 misfires once 12 seconds in, during the demo's pull; cylinder 5
        // twice at 26 seconds.
        let made = try paced(seconds: 40) { (block: String, t: Double) -> Int in
            let two = t >= 12 ? 1 : 0
            let five = t >= 26 ? 2 : 0
            switch block {
            case "06A1": return two + five
            case "06A3": return two
            case "06A6": return five
            default: return 0
            }
        }
        let reading = made.reading
        XCTAssertTrue(DriveSummaryMisfires.FreshRows(reading, rules: rules).isExact)
        let misfires = try XCTUnwrap(summary(reading).misfires)
        XCTAssertEqual(misfires.atStart, 0)
        XCTAssertEqual(misfires.atEnd, 3)
        XCTAssertEqual(misfires.cylinders.map(\.atEnd), [0, 1, 0, 0, 2, 0])
        XCTAssertEqual(misfires.added.map(\.cylinder), [2, 5], "the total's rises are the cylinders', so none is cylinder 0")
        XCTAssertEqual(misfires.added.map(\.count), [1, 2])

        for (added, block, count) in [(misfires.added[0], "06A3", 1), (misfires.added[1], "06A6", 2)] {
            let expected = try XCTUnwrap(window(made.fresh[block], reaching: count))
            XCTAssertEqual(added.since, DriveSummary.rounded(reading.rows[expected.since].elapsed, 1), block)
            XCTAssertEqual(added.seconds, DriveSummary.rounded(reading.rows[expected.row].elapsed, 1), block)
            // A block is read every few seconds, and the rise is placed between its own
            // two reads: not back to the first row where the old count appeared.
            XCTAssertGreaterThan(added.since, 5, block)
            XCTAssertLessThan(added.seconds - added.since, 8, block)

            // What the truck was doing over exactly those rows.
            let speeds = reading.rows[expected.since...expected.row].compactMap { rules.decode($0.replies)["speed"] }
            let fastest = try XCTUnwrap(speeds.max())
            XCTAssertEqual(added.mphHighest, DriveSummary.rounded(ImperialUnits.convert(fastest, unit: "km/h").value, 1))
            XCTAssertLessThanOrEqual(added.mphLowest ?? .infinity, added.mphHighest ?? 0)
            XCTAssertLessThanOrEqual(added.rpmLowest ?? .infinity, added.rpmHighest ?? 0)
            XCTAssertNotNil(added.loadHighest)
            XCTAssertFalse(added.gears.isEmpty)
        }
        // The first is during the demo's pull, where boost is estimated.
        XCTAssertNotNil(misfires.added[0].boostHighestPsi)
    }

    func testWithoutTheScheduleARiseIsPlacedInALongerStretchNeverAShorterOne() throws {
        let made = try paced(seconds: 30) { (block: String, t: Double) -> Int in
            block == "06A1" || block == "06A4" ? (t >= 15 ? 1 : 0) : 0
        }
        let exact = try XCTUnwrap(summary(made.reading).misfires?.added.first)
        // A row lost from the middle: the pace's cycle no longer fits the rows, so only
        // the reads that brought a change can be told apart.
        var lines = csvLines(made.reading)
        lines.remove(at: 20)
        let polls = made.reading.blocks.compactMap { Poll(key: $0) }
        let run = CaptureRun(polls: polls, listName: "test", tx: 0x7E0, rx: 0x7E8, out: "test.csv", madeBy: "test")
        let pace = made.reading.meta?.pace.flatMap { Poll(key: $0) }
        XCTAssertNotNil(pace)
        let meta = CaptureMeta(run: run, polls: polls, started: "2026-12-05T10:00:00.000000-07:00", pace: pace)
        let broken = try CaptureReading(csv: lines.joined(), sidecar: try meta.encoded())
        XCTAssertFalse(DriveSummaryMisfires.FreshRows(broken, rules: rules).isExact)
        let rough = try XCTUnwrap(summary(broken).misfires?.added.first)
        XCTAssertEqual(rough.cylinder, 3)
        XCTAssertEqual(rough.seconds, exact.seconds)
        XCTAssertLessThanOrEqual(rough.since, exact.since)
    }

    /// A recording's CSV again, a line to a row, each ending with a newline.
    private func csvLines(_ reading: CaptureReading) -> [String] {
        var out = ["time,elapsed_s," + reading.blocks.joined(separator: ",") + "\n"]
        for row in reading.rows {
            let cells = [row.time, String(format: "%.3f", row.elapsed)]
                + reading.blocks.map { (key: String) -> String in row.replies[key].map(Self.hex) ?? "ERR" }
            out.append(cells.joined(separator: ",") + "\n")
        }
        return out
    }

    func testAFallIsPassedOverAndTheRiseBackIsNotCounted() throws {
        let made = [
            MadeRow(t: 0, counts: ["06A1": 1, "06A4": 1], values: cruise(rpm: 1500, kmh: 40, gear: 3)),
            MadeRow(t: 2, counts: ["06A1": 1, "06A4": 1], values: cruise(rpm: 1600, kmh: 42, gear: 3)),
            // A reply that cannot be right: the count cannot fall within a recording.
            MadeRow(t: 4, counts: ["06A1": 0, "06A4": 0], values: cruise(rpm: 1700, kmh: 44, gear: 3)),
            // No answer: passed over too.
            MadeRow(t: 6, counts: ["06A1": nil, "06A4": nil], values: cruise(rpm: 1800, kmh: 46, gear: 3)),
            // Back where it was: not a new misfire.
            MadeRow(t: 8, counts: ["06A1": 1, "06A4": 1], values: cruise(rpm: 2400, kmh: 70, gear: 4)),
            MadeRow(t: 10, counts: ["06A1": 2, "06A4": 2], values: cruise(rpm: 2500, kmh: 72, gear: 4)),
            MadeRow(t: 12, counts: ["06A1": 2, "06A4": 2], values: cruise(rpm: 2500, kmh: 72, gear: 4)),
        ]
        let misfires = try XCTUnwrap(summary(try wholePass(made)).misfires)
        XCTAssertEqual(misfires.atStart, 1)
        XCTAssertEqual(misfires.atEnd, 2)
        XCTAssertEqual(misfires.cylinders.first { $0.number == 3 }?.atEnd, 2)
        XCTAssertEqual(misfires.added.count, 1)
        let added = try XCTUnwrap(misfires.added.first)
        XCTAssertEqual(added.cylinder, 3)
        XCTAssertEqual(added.count, 1)
        // From the last read that could be trusted, the one that read 1 again.
        XCTAssertEqual(added.since, 8)
        XCTAssertEqual(added.seconds, 10)
        XCTAssertEqual(added.mphLowest ?? 0, 43.5, accuracy: 0.1)
        XCTAssertEqual(added.mphHighest ?? 0, 44.7, accuracy: 0.1)
        XCTAssertEqual(added.rpmLowest, 2400)
        XCTAssertEqual(added.rpmHighest, 2500)
        XCTAssertEqual(added.gears, [4])
        XCTAssertEqual(added.loadHighest ?? 0, 30, accuracy: 0.5)
    }

    func testARiseInTheTotalAloneIsCylinderZero() throws {
        let made = (0..<10).map { (index: Int) -> MadeRow in
            MadeRow(t: Double(index), counts: ["06A1": index >= 6 ? 2 : 0], values: cruise(rpm: 1800, kmh: 50, gear: 4))
        }
        let misfires = try XCTUnwrap(summary(try wholePass(made, monitor: ["06A1"])).misfires)
        XCTAssertTrue(misfires.cylinders.isEmpty)
        XCTAssertEqual(misfires.atEnd, 2)
        XCTAssertEqual(misfires.added.map(\.cylinder), [0])
        XCTAssertEqual(misfires.added.first?.count, 2)
        XCTAssertEqual(misfires.added.first?.since, 5)
        XCTAssertEqual(misfires.added.first?.seconds, 6)
    }

    func testWhatNoCylinderAccountsForIsCylinderZero() throws {
        // The total rose by 3, cylinder 1 by only 1 in the same stretch.
        let made = (0..<10).map { (index: Int) -> MadeRow in
            MadeRow(t: Double(index), counts: ["06A1": index >= 4 ? 3 : 0, "06A2": index >= 4 ? 1 : 0],
                    values: cruise(rpm: 1800, kmh: 50, gear: 4))
        }
        let misfires = try XCTUnwrap(summary(try wholePass(made)).misfires)
        XCTAssertEqual(misfires.added.map(\.cylinder), [0, 1])
        XCTAssertEqual(misfires.added.map(\.count), [2, 1])
    }

    func testWithoutTheTotalTheCylindersAddUp() throws {
        let made = (0..<6).map { (index: Int) -> MadeRow in
            MadeRow(t: Double(index), counts: ["06A3": 2, "06A7": index >= 3 ? 1 : 0], values: cruise(rpm: 1800, kmh: 50, gear: 4))
        }
        let misfires = try XCTUnwrap(summary(try wholePass(made, monitor: Array(Self.monitor.dropFirst()))).misfires)
        XCTAssertEqual(misfires.atStart, 2)
        XCTAssertEqual(misfires.atEnd, 3)
        XCTAssertNil(misfires.tenDriveAverage)
        XCTAssertEqual(misfires.added.map(\.cylinder), [6])
    }

    func testARecordingWithoutTheMonitorsBlocksHasNoMisfires() throws {
        let reading = try DemoDrive.reading(seconds: 10, rules: rules)
        XCTAssertNil(summary(reading).misfires)
        XCTAssertNil(DriveSummary.make(reading: try CaptureReading(csv: "time,elapsed_s,06A1\n"), rules: rules,
                                       inputs: .init(name: "empty")).misfires)
    }

    func testTheCountsStayAtZeroWhenNoneWereCounted() throws {
        let made = (0..<5).map { MadeRow(t: Double($0), counts: [:], values: cruise(rpm: 1800, kmh: 50, gear: 4)) }
        let misfires = try XCTUnwrap(summary(try wholePass(made)).misfires)
        XCTAssertEqual(misfires.atStart, 0)
        XCTAssertEqual(misfires.atEnd, 0)
        XCTAssertEqual(misfires.cylinders.count, 6)
        XCTAssertTrue(misfires.added.isEmpty)
    }

    // MARK: Nothing else in the summary

    func testTheNewStandardFieldsAddNothingButTheMisfires() throws {
        // A misfire count and the standard trims flipping one bit now and then: were the
        // bytes unnamed, they would be listed as switches.
        let trims: [String: (Double) -> [UInt8]] = Dictionary(uniqueKeysWithValues: ["0106", "0107", "0108", "0109"].map {
            (key: String) -> (String, (Double) -> [UInt8]) in
            let pid = UInt8(key.suffix(2), radix: 16) ?? 0
            return (key, { (t: Double) -> [UInt8] in [pid, Int(t) % 20 < 10 ? 0x80 : 0x81] })
        })
        let made = (0..<200).map { (index: Int) -> MadeRow in
            let flip = (index / 50) % 2 == 1 ? 2 : 0
            return MadeRow(t: Double(index) * 0.5, counts: ["06A1": flip, "06A2": flip], values: cruise(rpm: 1800, kmh: 50, gear: 4))
        }
        let summary = summary(try wholePass(made, extra: trims))
        let named = StandardFields.recordingOnlyPolls.map(\.key)
        XCTAssertTrue(summary.switches.filter { named.contains($0.block) }.isEmpty, "\(summary.switches)")
        let fields = Set(StandardFields.recordingOnly.map(\.name))
        XCTAssertTrue(summary.extremes.filter { fields.contains($0.field) }.isEmpty)
        XCTAssertTrue(summary.traces.filter { fields.contains($0.field) }.isEmpty)
        XCTAssertNotNil(summary.misfires)
    }

    // MARK: The file

    func testASummaryFromBeforeMisfiresWereKeptStillReads() throws {
        // A summary without misfires is written without the key, just as every summary
        // was before it existed, and the version is the same, so those files are used.
        var sample = DriveSummary.sample
        XCTAssertTrue(String(decoding: try sample.encoded(), as: UTF8.self).contains("\"misfires\""))
        sample.misfires = nil
        let old = try sample.encoded()
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("misfires"))
        let back = try DriveSummary(data: old)
        XCTAssertNil(back.misfires)
        XCTAssertEqual(back, sample)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let csv = folder.appendingPathComponent("drive-0815.csv")
        try old.write(to: DriveSummary.url(beside: csv))
        XCTAssertEqual(DriveSummary.saved(beside: csv), sample)
    }

    func testTheFileNamesWhatTheReportJobReads() throws {
        let text = String(decoding: try DriveSummary.sample.encoded(), as: UTF8.self)
        for key in ["\"misfires\"", "\"atStart\"", "\"atEnd\"", "\"tenDriveAverage\"", "\"cylinders\"", "\"number\"",
                    "\"added\"", "\"cylinder\"", "\"count\"", "\"seconds\"", "\"since\"", "\"mphLowest\"", "\"mphHighest\"",
                    "\"rpmLowest\"", "\"rpmHighest\"", "\"loadHighest\"", "\"gears\"", "\"boostHighestPsi\""] {
            XCTAssertTrue(text.contains(key), key)
        }
        XCTAssertFalse(text.contains("\"during\""), "worked out, not saved")
        let back = try DriveSummary(data: try DriveSummary.sample.encoded())
        XCTAssertEqual(back.misfires, DriveSummary.sample.misfires)
    }

    func testFollowingACount() {
        func read(_ row: Int, _ count: Int) -> DriveSummaryMisfires.Read {
            DriveSummaryMisfires.Read(row: row, time: Double(row), count: count, average: nil)
        }
        XCTAssertNil(DriveSummaryMisfires.follow([]))
        let counter = DriveSummaryMisfires.follow([read(0, 2), read(3, 2), read(5, 1), read(7, 4), read(9, 3), read(11, 4), read(13, 5)])
        XCTAssertEqual(counter?.atStart, 2)
        XCTAssertEqual(counter?.atEnd, 5)
        XCTAssertEqual(counter?.rises.map(\.count), [2, 1])
        XCTAssertEqual(counter?.rises.map(\.sinceRow), [3, 11])
        XCTAssertEqual(counter?.rises.map(\.row), [7, 13])
    }
}
