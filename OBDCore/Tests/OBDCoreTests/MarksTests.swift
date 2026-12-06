import XCTest
@testable import OBDCore

final class MarksTests: XCTestCase {

    private var folder: URL!
    private let zone = TimeZone(secondsFromGMT: -7 * 3600)!
    private let started = Date(timeIntervalSince1970: 1_796_500_000)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("marks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testTheFileSitsBesideTheCapture() {
        let csv = folder.appendingPathComponent("cold-start-1.csv")
        XCTAssertEqual(MarkLogFormat.url(beside: csv).lastPathComponent, "cold-start-1.marks.csv")
        XCTAssertEqual(MarkLogFormat.url(beside: csv).deletingLastPathComponent().path, folder.path)
    }

    func testARowIsTimeElapsedAndSource() {
        let line = MarkLogFormat.line(
            time: started.addingTimeInterval(12.512), elapsed: 12.512, source: .watch, timeZone: zone
        )
        XCTAssertEqual(line, CaptureFormat.timestamp(started.addingTimeInterval(12.512), timeZone: zone) + ",12.512,watch\n")
    }

    func testNothingIsWrittenUntilTheFirstMark() throws {
        let csv = folder.appendingPathComponent("drive.csv")
        let writer = MarkWriter(beside: csv, started: started, timeZone: zone)
        XCTAssertFalse(FileManager.default.fileExists(atPath: writer.url.path))
        writer.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: writer.url.path))
    }

    func testMarksAreOnDiskAsTheyAreWrittenAndReadBack() throws {
        let csv = folder.appendingPathComponent("drive.csv")
        let writer = MarkWriter(beside: csv, started: started, timeZone: zone)

        let first = try writer.write(at: started.addingTimeInterval(3.2504), source: .phone)
        XCTAssertEqual(first, DriveMark(elapsed: 3.25, source: .phone))
        // Before the file is closed.
        XCTAssertEqual(try MarkReader.load(writer.url), [first])

        try writer.write(at: started.addingTimeInterval(41), source: .watch)
        writer.close()
        writer.close()

        let text = try String(contentsOf: writer.url, encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "\n").first, "time,elapsed_s,source")
        XCTAssertEqual(try MarkReader.load(writer.url), [
            DriveMark(elapsed: 3.25, source: .phone),
            DriveMark(elapsed: 41, source: .watch),
        ])
        XCTAssertEqual(writer.marks.count, 2)
        XCTAssertThrowsError(try writer.write(at: started.addingTimeInterval(50), source: .phone))
    }

    func testTheFileNeverRunsBackwards() throws {
        let csv = folder.appendingPathComponent("drive.csv")
        let writer = MarkWriter(beside: csv, started: started, timeZone: zone)
        // A tap timed before the recording began, as a watch's clock might have it.
        XCTAssertEqual(try writer.write(at: started.addingTimeInterval(-2), source: .watch).elapsed, 0)
        XCTAssertEqual(try writer.write(at: started.addingTimeInterval(10), source: .phone).elapsed, 10)
        // A watch's tap that arrives late, timed before the mark already written.
        XCTAssertEqual(try writer.write(at: started.addingTimeInterval(8), source: .watch).elapsed, 10)
        writer.close()
        XCTAssertEqual(try MarkReader.load(writer.url).map(\.elapsed), [0, 10, 10])
    }

    func testReadingToleratesWhatAFileMayHold() throws {
        // A byte-order mark, Windows line endings, a column added later, a bad row, an
        // unknown source and a last line cut short.
        let text = "\u{FEFF}time,elapsed_s,source,note\r\n"
            + "2026-12-05T13:40:02.000000-07:00,2.000,watch,knock\r\n"
            + "nonsense\r\n"
            + "2026-12-05T13:40:09.000000-07:00,9.000,dash,\r\n"
            + "2026-12-05T13:40:05.500000-07:00,5.500,phone,\r\n"
            + "2026-12-05T13:41:00.000000-07:00,60.0"
        XCTAssertEqual(try MarkReader.read(text), [
            DriveMark(elapsed: 2, source: .watch),
            DriveMark(elapsed: 5.5, source: .phone),
            DriveMark(elapsed: 9, source: .phone),
        ])
        XCTAssertEqual(try MarkReader.read("time,elapsed_s,source\n"), [])
        XCTAssertThrowsError(try MarkReader.read("lat,lon\n1,2\n"))
        XCTAssertThrowsError(try MarkReader.read(""))
    }
}
