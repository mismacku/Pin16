import XCTest
@testable import OBDCore

final class CaptureTests: XCTestCase {

    private let denver = TimeZone(identifier: "America/Denver")!
    /// 2026-12-05 13:40:02.512 in Denver (UTC-7).
    private let start = Date(timeIntervalSince1970: 1_796_428_800 + 20 * 3600 + 40 * 60 + 2.512)

    private func polls(_ keys: String...) -> [Poll] {
        keys.compactMap { Poll(key: $0) }
    }

    private func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { offset in
            let from = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[from..<hex.index(from, offsetBy: 2)], radix: 16)!
        }
    }

    private func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("capture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testTimestampsAreRFC3339WithMicrosecondsAndTheOffset() {
        XCTAssertEqual(CaptureFormat.timestamp(start, timeZone: denver), "2026-12-05T13:40:02.512000-07:00")
        XCTAssertEqual(CaptureFormat.timestamp(start, timeZone: TimeZone(secondsFromGMT: 0)!),
                       "2026-12-05T20:40:02.512000+00:00")
        XCTAssertEqual(CaptureFormat.timestamp(start, timeZone: TimeZone(secondsFromGMT: 5 * 3600 + 1800)!),
                       "2026-12-06T02:10:02.512000+05:30")
        // In summer Denver is six hours behind.
        let july = Date(timeIntervalSince1970: 1_783_000_000)
        XCTAssertTrue(CaptureFormat.timestamp(july, timeZone: denver).hasSuffix("-06:00"))
        // A fraction that rounds up carries into the seconds.
        let nearly = Date(timeIntervalSince1970: 1_796_428_800 + 59.9999996)
        XCTAssertEqual(CaptureFormat.timestamp(nearly, timeZone: TimeZone(secondsFromGMT: 0)!),
                       "2026-12-05T00:01:00.000000+00:00")
        XCTAssertEqual(CaptureFormat.day(start, timeZone: denver), "2026-12-05")
    }

    func testTheHeaderAndRowsAreTheCaptureFormats() {
        let columns = polls("2101", "21ad", "01:33")
        XCTAssertEqual(CaptureFormat.header(polls: columns), "time,elapsed_s,2101,21AD,0133\n")

        let row = CaptureRow(time: start, elapsed: 0, replies: [
            "2101": bytes("01BA002F0B"),
            "0133": bytes("3351"),
        ])
        XCTAssertEqual(CaptureFormat.line(row, polls: columns, timeZone: denver),
                       "2026-12-05T13:40:02.512000-07:00,0.000,01ba002f0b,ERR,3351\n")

        let later = CaptureRow(time: start.addingTimeInterval(0.7184), elapsed: 0.7184, replies: [:])
        XCTAssertEqual(CaptureFormat.line(later, polls: columns, timeZone: denver),
                       "2026-12-05T13:40:03.230400-07:00,0.718,ERR,ERR,ERR\n")
        XCTAssertEqual(CaptureFormat.ids(columns), "21:01,21:AD,01:33")
    }

    func testFileNamesHaveNoSpaces() {
        XCTAssertEqual(CaptureFormat.fileName("Cold start #2", fallback: "x"), "cold-start-2")
        XCTAssertEqual(CaptureFormat.fileName("  freeway_pull-3  ", fallback: "x"), "freeway_pull-3")
        XCTAssertEqual(CaptureFormat.fileName("../../etc/passwd", fallback: "x"), "etc-passwd")
        XCTAssertEqual(CaptureFormat.fileName("   ", fallback: "drive-1340"), "drive-1340")
        XCTAssertEqual(CaptureFormat.fileName("ÉCU ✓", fallback: "x"), "cu")
    }

    func testIDsAreReadInTheOwnersFormsAndOnlyLiveDataOnesAreKept() {
        let pasted = CaptureIDs.parse("21:01,21:37,21:03, 01:06\n0108 21ad;2101")
        XCTAssertEqual(pasted.polls.map(\.key), ["2101", "2137", "2103", "0106", "0108", "21AD"])
        XCTAssertEqual(pasted.rejected, [])

        // Anything that is not a live-data read is refused, whatever it looks like.
        let refused = CaptureIDs.parse("2E01 3101 1001 0400 14FF 27 01 0902 1A90 zz 210 21011")
        XCTAssertEqual(refused.polls, [])
        XCTAssertEqual(refused.rejected.count, 12)
        XCTAssertEqual(CaptureIDs.parse("").polls, [])

        for poll in pasted.polls {
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request))
        }
        for service in CaptureIDs.services {
            XCTAssertEqual(ReadOnlyPolicy.readServices[service], 2)
        }
    }

    func testAPassIsEachBlockOnceInOrderTimedFromItsFirst() {
        let columns = polls("2101", "2125", "0133")
        var pass = CapturePass(polls: columns)
        XCTAssertEqual(pass.wanted.key, "2101")
        XCTAssertNil(pass.take(bytes("01aa"), asked: start.addingTimeInterval(1.0), captureStarted: start))
        XCTAssertEqual(pass.wanted.key, "2125")
        // No answer: the cell will read ERR.
        XCTAssertNil(pass.take(nil, asked: start.addingTimeInterval(1.2), captureStarted: start))
        XCTAssertEqual(pass.wanted.key, "0133")
        let row = pass.take(bytes("3351"), asked: start.addingTimeInterval(1.4), captureStarted: start)
        XCTAssertEqual(row, CaptureRow(time: start.addingTimeInterval(1.0), elapsed: 1.0,
                                       replies: ["2101": bytes("01aa"), "0133": bytes("3351")]))

        // The next row starts clean.
        XCTAssertEqual(pass.wanted.key, "2101")
        XCTAssertNil(pass.take(bytes("01bb"), asked: start.addingTimeInterval(2.0), captureStarted: start))
        XCTAssertNil(pass.take(bytes("2500"), asked: start.addingTimeInterval(2.1), captureStarted: start))
        let second = pass.take(nil, asked: start.addingTimeInterval(2.2), captureStarted: start)
        XCTAssertEqual(second?.replies, ["2101": bytes("01bb"), "2125": bytes("2500")])
        XCTAssertEqual(second?.elapsed, 2.0)

        var single = CapturePass(polls: polls("2101"))
        XCTAssertNotNil(single.take(bytes("01"), asked: start, captureStarted: start))
        XCTAssertNotNil(single.take(nil, asked: start, captureStarted: start))
    }

    func testEveryGroupIsReadOnlyLiveDataWithAPlainName() throws {
        var ids = Set<String>()
        for group in CaptureGroups.all {
            XCTAssertTrue(ids.insert(group.id).inserted, group.id)
            XCTAssertFalse(group.title.isEmpty)
            XCTAssertFalse(group.detail.isEmpty)
            XCTAssertFalse(group.polls.isEmpty, group.id)
            // Named for what it shows: no block ids in what the owner reads.
            XCTAssertNil((group.title + group.detail).range(of: "[0-9A-F]{2}:[0-9A-F]{2}|\\b2[0-9A-F]{3}\\b", options: .regularExpression), group.id)
            for poll in group.polls {
                XCTAssertTrue(CaptureIDs.services.contains(poll.service), group.id)
                XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request))
            }
        }
        XCTAssertEqual(CaptureGroups.all.first { $0.id == "misfire" }?.polls.map(\.key), ["2145"])
        XCTAssertEqual(CaptureGroups.all.first { $0.id == "misfire-monitor" }?.polls.count, 7)
    }

    func testTheStandardGroupsAreTheRulesFilesBlocksAndTheBarometer() throws {
        // The knock and misfire blocks are in the rules file but ticked only by choice, so
        // a recording reads no more blocks than it did unless the owner asks for them.
        let byChoice: Set<Poll> = [Poll(key: "2137")!, Poll(key: "2145")!]
        let fromFile = try Rules.bundled().polls.filter { !byChoice.contains($0) }
        let standard = CaptureGroups.polls(for: CaptureGroups.standard)
        XCTAssertEqual(Set(standard), Set(fromFile).union([Poll(key: "0133")!]))
        XCTAssertEqual(standard.count, fromFile.count + 1)
        XCTAssertEqual(standard.first?.key, "2101")
        XCTAssertFalse(CaptureGroups.standard.contains("knock"))
        XCTAssertFalse(CaptureGroups.standard.contains("misfire"))

        // Every block the app decodes can be ticked: the air-fuel sensors' two are a group.
        let everything = CaptureGroups.polls(for: Set(CaptureGroups.all.map(\.id)))
        XCTAssertTrue(Set(try Rules.bundled().addingStandardFields().polls).isSubset(of: Set(everything)))

        // Ticking more adds their blocks after, each once, in the catalogue's order.
        let more = CaptureGroups.polls(for: CaptureGroups.standard.union(["misfire", "knock"]))
        XCTAssertEqual(more.suffix(2).map(\.key), ["2137", "2145"])
        XCTAssertEqual(CaptureGroups.polls(for: ["knock", "no-such-group"]).map(\.key), ["2137"])
        XCTAssertEqual(CaptureGroups.polls(for: []), [])
        XCTAssertEqual(CaptureGroups.summary(of: ["knock", "engine"]), "Engine basics, Knock")
    }

    func testACaptureIsACSVAndASidecarTheOwnersToolsRead() throws {
        let folder = try scratch().appendingPathComponent("2026-12-05")
        let columns = polls("2101", "2125", "0133")
        let writer = try CaptureWriter(
            directory: folder, name: "drive-1340", polls: columns, listName: "Driveline",
            tx: 0x7E0, rx: 0x7E8, madeBy: "Pin16 test", started: start, timeZone: denver
        )
        XCTAssertEqual(writer.csvURL.lastPathComponent, "drive-1340.csv")
        XCTAssertEqual(writer.sidecarURL.lastPathComponent, "drive-1340.csv.meta.json")
        XCTAssertEqual(writer.name, "drive-1340")

        // Before the first row the sidecar is there, unfinished.
        var meta = try CaptureMeta(data: Data(contentsOf: writer.sidecarURL))
        XCTAssertEqual(meta.format, 1)
        XCTAssertEqual(meta.polls, ["2101", "2125", "0133"])
        XCTAssertEqual(meta.started, "2026-12-05T13:40:02.512000-07:00")
        XCTAssertNil(meta.finished)
        XCTAssertEqual(meta.samples, 0)
        XCTAssertEqual(meta.run.meta, "run")
        XCTAssertEqual(meta.run.ids, "21:01,21:25,01:33")
        XCTAssertEqual(meta.run.tx, 2016)
        XCTAssertEqual(meta.run.rx, 2024)
        XCTAssertEqual(meta.run.baud, 500_000)
        XCTAssertEqual(meta.run.out, "drive-1340.csv")
        XCTAssertEqual(meta.run.config, "Pin16 list: Driveline")

        let blocks = DemoAdapter.capturedBlocks
        try writer.write(CaptureRow(time: start, elapsed: 0, replies: [
            "2101": bytes(blocks["2101"]!), "2125": bytes(blocks["2125"]!), "0133": bytes("3351"),
        ]))
        try writer.write(CaptureRow(time: start.addingTimeInterval(0.25), elapsed: 0.25, replies: [
            "2101": bytes(blocks["2101"]!),
        ]))

        // Every row is on disk before the capture is finished.
        let early = try String(contentsOf: writer.csvURL, encoding: .utf8)
        XCTAssertEqual(early.split(separator: "\n").count, 3)

        try writer.finish(at: start.addingTimeInterval(2))
        try writer.finish(error: "ignored", at: start.addingTimeInterval(9))
        XCTAssertThrowsError(try writer.write(CaptureRow(time: start, elapsed: 3, replies: [:])))

        let csv = try String(contentsOf: writer.csvURL, encoding: .utf8)
        XCTAssertEqual(csv, """
            time,elapsed_s,2101,2125,0133
            2026-12-05T13:40:02.512000-07:00,0.000,\(blocks["2101"]!),\(blocks["2125"]!),3351
            2026-12-05T13:40:02.762000-07:00,0.250,\(blocks["2101"]!),ERR,ERR

            """)

        meta = try CaptureMeta(data: Data(contentsOf: writer.sidecarURL))
        XCTAssertEqual(meta.finished, "2026-12-05T13:40:04.512000-07:00")
        XCTAssertEqual(meta.samples, 2)
        XCTAssertEqual(meta.run.rate, 1)
        XCTAssertNil(meta.error)

        // The sidecar's JSON has the keys the owner's reader looks for, and no escaped slashes.
        let text = try String(contentsOf: writer.sidecarURL, encoding: .utf8)
        for key in ["\"format\"", "\"run\"", "\"polls\"", "\"started\"", "\"finished\"", "\"samples\"", "\"meta\" : \"run\""] {
            XCTAssertTrue(text.contains(key), key)
        }
        XCTAssertFalse(text.contains("\\/"))
    }

    func testACaptureIsNeverWrittenOverAndSaysWhatStoppedIt() throws {
        let folder = try scratch()
        func make() throws -> CaptureWriter {
            try CaptureWriter(directory: folder, name: "idle", polls: polls("2101"), listName: "",
                              tx: 0x7E0, rx: 0x7E8, madeBy: "Pin16 test", started: start, timeZone: denver)
        }
        let first = try make()
        let second = try make()
        let third = try make()
        XCTAssertEqual([first, second, third].map(\.name), ["idle", "idle-2", "idle-3"])

        try second.finish(error: "The ECU stopped answering.", at: start.addingTimeInterval(1))
        let meta = try CaptureMeta(data: Data(contentsOf: second.sidecarURL))
        XCTAssertEqual(meta.error, "The ECU stopped answering.")
        XCTAssertEqual(meta.samples, 0)
        XCTAssertNil(meta.run.config)

        // The first was never finished: its sidecar still says so.
        XCTAssertNil(try CaptureMeta(data: Data(contentsOf: first.sidecarURL)).finished)
    }

    func testACaptureOnlyTakesReadOnlyBlocks() throws {
        let folder = try scratch()
        XCTAssertThrowsError(try CaptureWriter(
            directory: folder, name: "bad", polls: [Poll(service: 0x2E, id: 0x01)], listName: "",
            tx: 0x7E0, rx: 0x7E8, madeBy: "Pin16 test"))
        XCTAssertThrowsError(try CaptureWriter(
            directory: folder, name: "empty", polls: [], listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "Pin16 test"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
