import XCTest
@testable import OBDCore

final class CaptureReaderTests: XCTestCase {

    private let denver = TimeZone(identifier: "America/Denver")!
    private let start = Date(timeIntervalSince1970: 1_796_428_800 + 20 * 3600 + 40 * 60 + 2.512)

    private func bytes(_ hex: String) -> [UInt8] {
        DemoAdapter.bytes(fromHex: hex)!
    }

    private func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("reader-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A capture as the app writes one: three rows, the second missing two blocks.
    private func written(finish: Bool = true) throws -> CaptureWriter {
        let polls = ["2101", "2125", "0133"].compactMap { Poll(key: $0) }
        let writer = try CaptureWriter(
            directory: try scratch(), name: "drive", polls: polls, listName: "Driveline",
            tx: 0x7E0, rx: 0x7E8, madeBy: "Pin16 test", started: start, timeZone: denver
        )
        let blocks = DemoAdapter.capturedBlocks
        try writer.write(CaptureRow(time: start, elapsed: 0, replies: [
            "2101": bytes(blocks["2101"]!), "2125": bytes(blocks["2125"]!), "0133": bytes("3351"),
        ]))
        try writer.write(CaptureRow(time: start.addingTimeInterval(0.5), elapsed: 0.5, replies: [
            "2101": bytes(blocks["2101"]!),
        ]))
        try writer.write(CaptureRow(time: start.addingTimeInterval(1.25), elapsed: 1.25, replies: [
            "2101": bytes(blocks["2101"]!), "0133": bytes("3352"),
        ]))
        if finish {
            try writer.finish(at: start.addingTimeInterval(2))
        }
        return writer
    }

    func testAWrittenCaptureReadsBackRowForRow() throws {
        let writer = try written()
        let reading = try CaptureReading.load(csv: writer.csvURL)

        XCTAssertEqual(reading.blocks, ["2101", "2125", "0133"])
        XCTAssertEqual(reading.rows.count, 3)
        XCTAssertEqual(reading.rows.map(\.elapsed), [0, 0.5, 1.25])
        XCTAssertEqual(reading.duration, 1.25)
        XCTAssertEqual(reading.rows[0].time, "2026-12-05T13:40:02.512000-07:00")
        XCTAssertEqual(reading.rows[0].replies["2101"], bytes(DemoAdapter.capturedBlocks["2101"]!))
        XCTAssertEqual(reading.rows[0].replies["0133"], [0x33, 0x51])
        // ERR cells have no entry.
        XCTAssertEqual(Set(reading.rows[1].replies.keys), ["2101"])

        XCTAssertEqual(reading.meta?.samples, 3)
        XCTAssertEqual(reading.meta?.polls, ["2101", "2125", "0133"])
    }

    func testTheRowAtAPositionIsTheLastToBeginByThen() throws {
        let reading = try CaptureReading.load(csv: try written().csvURL)
        XCTAssertEqual(reading.row(at: -1)?.elapsed, 0)
        XCTAssertEqual(reading.row(at: 0)?.elapsed, 0)
        XCTAssertEqual(reading.row(at: 0.49)?.elapsed, 0)
        XCTAssertEqual(reading.row(at: 0.5)?.elapsed, 0.5)
        XCTAssertEqual(reading.row(at: 1.0)?.elapsed, 0.5)
        XCTAssertEqual(reading.row(at: 99)?.elapsed, 1.25)
        XCTAssertNil(try CaptureReading(csv: "time,elapsed_s,2101\n").row(at: 0))
    }

    func testAMissingOrBrokenSidecarIsNotAnError() throws {
        let writer = try written(finish: false)
        try FileManager.default.removeItem(at: writer.sidecarURL)
        let reading = try CaptureReading.load(csv: writer.csvURL)
        XCTAssertNil(reading.meta)
        XCTAssertEqual(reading.rows.count, 3)

        let broken = try CaptureReading(csv: "time,elapsed_s,2101\n", sidecar: Data("{".utf8))
        XCTAssertNil(broken.meta)
    }

    func testACutShortWindowsFileWithOddCellsStillReads() throws {
        let text = "\u{FEFF}time,elapsed_s,2101,21ad\r\n"
            + "t0,0.000,01aa,ERR\r\n"
            + "t1,0.300,,ADff\r\n"
            + "t2,oops,01bb,adff\r\n"     // not a time: skipped
            + "t3,0.400,01cc\r\n"          // too few cells: skipped
            + "t4,0.200,01dd,zz\r\n"       // earlier than the row above: held at 0.3; zz is not hex
            + "t5,0.900,01ee,ad"           // cut short: no newline
        let reading = try CaptureReading(csv: text)
        XCTAssertEqual(reading.blocks, ["2101", "21AD"])
        XCTAssertEqual(reading.rows.map(\.time), ["t0", "t1", "t4"])
        XCTAssertEqual(reading.rows.map(\.elapsed), [0, 0.3, 0.3])
        XCTAssertEqual(reading.rows[0].replies, ["2101": [0x01, 0xAA]])
        XCTAssertEqual(reading.rows[1].replies, ["21AD": [0xAD, 0xFF]])
        XCTAssertEqual(reading.rows[2].replies, ["2101": [0x01, 0xDD]])
    }

    func testAFileThatIsNotACaptureIsRefused() {
        for text in ["", "elapsed_s,time\n0,0\n", "date,elapsed_s,2101\n", "hello", "time\n"] {
            XCTAssertThrowsError(try CaptureReading(csv: text), text) { error in
                XCTAssertEqual(error as? CaptureReadError, .notACapture)
            }
        }
        XCTAssertNoThrow(try CaptureReading(csv: "time,elapsed_s\n"))
    }

    func testEachDecodableFieldHasItsSeries() throws {
        let reading = try CaptureReading.load(csv: try written().csvURL)
        let rules = try Rules.bundled().addingStandardFields()
        let series = reading.series(rules: rules)
        let names = series.map(\.field.name)

        // Fields of the engine and shift-range blocks, and the barometer; nothing from
        // blocks that were not recorded.
        XCTAssertTrue(names.contains("rpm"))
        XCTAssertTrue(names.contains("gear_bits"))
        XCTAssertFalse(names.contains("atf_temp"))
        XCTAssertFalse(names.contains("trim_b1"))
        XCTAssertFalse(names.contains("cam_target_b1"))

        let rpm = try XCTUnwrap(series.first { $0.field.name == "rpm" })
        XCTAssertEqual(rpm.points.map(\.elapsed), [0, 0.5, 1.25])
        XCTAssertEqual(rpm.points[0].value, 3942.75, accuracy: 1e-9)

        // The transmission block answered once.
        let range = try XCTUnwrap(series.first { $0.field.name == "gear_bits" })
        XCTAssertEqual(range.points, [SeriesPoint(elapsed: 0, value: 24)])

        // In the rules' order.
        let order = rules.fields.map(\.name).filter { names.contains($0) }
        XCTAssertEqual(names, order)
    }

    func testThinningKeepsEachRunsHighAndLow() {
        let field = Field(name: "x", poll: "2101", byteOffset: 1)
        var points: [SeriesPoint] = []
        for index in 0..<1000 {
            points.append(SeriesPoint(elapsed: Double(index), value: index == 517 ? 900 : Double(index % 7)))
        }
        let series = FieldSeries(field: field, points: points)
        let thin = series.thinned(to: 100)
        XCTAssertLessThanOrEqual(thin.points.count, 100)
        XCTAssertTrue(thin.points.contains(SeriesPoint(elapsed: 517, value: 900)))
        XCTAssertEqual(thin.points.map(\.elapsed), thin.points.map(\.elapsed).sorted())
        XCTAssertEqual(series.thinned(to: 5000), series)
        XCTAssertEqual(series.thinned(to: 1), series)
    }

    func testAGPSTrackReadsByColumnName() throws {
        let text = """
            time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m\r
            t0,0.000,10.5,-20.25,12.5,90,1500,5\r
            t1,1.000,,,,,,\r
            t2,2.000,10.6,-20.30,,,,\r
            t3,3.000,95,0,1,,,\r
            t4,4.0
            """
        let points = try TrackReader.read(text)
        XCTAssertEqual(points, [
            RecordedFix(elapsed: 0, latitude: 10.5, longitude: -20.25, speed: 12.5),
            RecordedFix(elapsed: 2, latitude: 10.6, longitude: -20.30, speed: nil),
        ])
        XCTAssertThrowsError(try TrackReader.read("time,elapsed_s,x,y\n"))
    }
}
