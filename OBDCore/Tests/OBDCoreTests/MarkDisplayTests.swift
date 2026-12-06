import XCTest
@testable import OBDCore

final class MarkDisplayTests: XCTestCase {

    func testAJumpLandsTwoSecondsBeforeTheMark() {
        let mark = DriveMark(elapsed: 42.5, source: .watch)
        XCTAssertEqual(MarkDisplay.jumpTarget(for: mark, duration: 120), 40.5, accuracy: 0.0001)
    }

    func testAJumpNeverGoesBeforeTheStart() {
        let mark = DriveMark(elapsed: 1.2, source: .phone)
        XCTAssertEqual(MarkDisplay.jumpTarget(for: mark, duration: 120), 0)
    }

    func testAJumpNeverGoesPastTheEnd() {
        // A mark tapped after the last row was written.
        let mark = DriveMark(elapsed: 130, source: .phone)
        XCTAssertEqual(MarkDisplay.jumpTarget(for: mark, duration: 100), 100)
    }

    func testANegativeLeadIsTakenAsNone() {
        let mark = DriveMark(elapsed: 10, source: .phone)
        XCTAssertEqual(MarkDisplay.jumpTarget(for: mark, duration: 100, lead: -5), 10)
    }

    func testCountsAreWordedForOneAndMany() {
        XCTAssertEqual(MarkDisplay.count(0), "0 marks")
        XCTAssertEqual(MarkDisplay.count(1), "1 mark")
        XCTAssertEqual(MarkDisplay.count(12), "12 marks")
    }

    func testSourcesAreNamed() {
        XCTAssertEqual(MarkDisplay.source(.phone), "Phone")
        XCTAssertEqual(MarkDisplay.source(.watch), "Watch")
    }

    func testTheCountBesideACaptureIsReadFromItsMarksFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("markdisplay-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let csv = folder.appendingPathComponent("drive.csv")

        XCTAssertEqual(MarkDisplay.count(beside: csv), 0)

        let started = Date(timeIntervalSince1970: 1_796_500_000)
        let writer = MarkWriter(beside: csv, started: started)
        try writer.write(at: started.addingTimeInterval(3), source: .phone)
        try writer.write(at: started.addingTimeInterval(9), source: .watch)
        writer.close()
        XCTAssertEqual(MarkDisplay.count(beside: csv), 2)
    }

    func testAnUnreadableMarksFileCountsAsNone() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("markdisplay-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let csv = folder.appendingPathComponent("drive.csv")
        try Data("not,a,marks,file\n".utf8).write(to: MarkLogFormat.url(beside: csv))
        XCTAssertEqual(MarkDisplay.count(beside: csv), 0)
    }
}
