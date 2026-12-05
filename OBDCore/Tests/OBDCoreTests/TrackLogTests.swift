import XCTest
@testable import OBDCore

final class TrackLogTests: XCTestCase {

    private let denver = TimeZone(identifier: "America/Denver")!
    /// 2026-12-05 13:40:02.512 in Denver (UTC-7).
    private let start = Date(timeIntervalSince1970: 1_796_428_800 + 20 * 3600 + 40 * 60 + 2.512)

    /// A made-up place on the equator, where a degree of longitude is easy to reckon.
    private let origin = TrackPoint(latitude: 0, longitude: 10)

    private func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("track-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A point `metres` east of the origin.
    private func east(_ metres: Double) -> TrackPoint {
        TrackPoint(latitude: 0, longitude: 10 + metres / (TrackMath.earthRadius * .pi / 180))
    }

    func testDistanceAlongTheEquatorAndAMeridian() {
        let degree = TrackMath.earthRadius * .pi / 180
        XCTAssertEqual(TrackMath.distance(origin, TrackPoint(latitude: 0, longitude: 11)), degree, accuracy: 1e-6)
        XCTAssertEqual(TrackMath.distance(TrackPoint(latitude: 40, longitude: -100),
                                          TrackPoint(latitude: 41, longitude: -100)), degree, accuracy: 1e-6)
        XCTAssertEqual(TrackMath.distance(origin, origin), 0)
        // At 60 degrees north a degree of longitude is about half as long.
        let north = TrackMath.distance(TrackPoint(latitude: 60, longitude: 0), TrackPoint(latitude: 60, longitude: 0.001))
        XCTAssertEqual(north, degree * 0.001 * 0.5, accuracy: 0.01)
    }

    func testLengthSumsTheSteps() {
        let points = [origin, east(100), east(250), east(200)]
        XCTAssertEqual(TrackMath.length(points), 300, accuracy: 1e-6)
        XCTAssertEqual(TrackMath.length([origin]), 0)
        XCTAssertEqual(TrackMath.length([]), 0)
    }

    func testThinningDropsPointsCloseToTheLastKept() {
        let points = (0...100).map { east(Double($0)) } // a point every metre
        // A hair under five metres, so that rounding cannot drop every fifth point.
        let kept = TrackMath.thinned(points, spacing: 4.99, limit: 1000)
        XCTAssertEqual(kept.count, 21)
        XCTAssertEqual(kept.first, origin)
        XCTAssertEqual(TrackMath.length(kept), 100, accuracy: 1e-6)
    }

    func testThinnerKeepsTheDistanceAndIgnoresDrift() {
        var thinner = TrackThinner(spacing: 4.99, limit: 1000)
        XCTAssertTrue(thinner.add(origin))
        // A parked phone wandering a metre or two goes nowhere.
        XCTAssertFalse(thinner.add(east(1.5)))
        XCTAssertFalse(thinner.add(east(-2)))
        XCTAssertEqual(thinner.distance, 0)
        XCTAssertTrue(thinner.add(east(50)))
        XCTAssertEqual(thinner.distance, 50, accuracy: 1e-6)
        // Creeping along a metre at a time still adds up.
        for step in 1...20 {
            thinner.add(east(50 + Double(step)))
        }
        XCTAssertEqual(thinner.distance, 70, accuracy: 1e-6)
        thinner.clear()
        XCTAssertTrue(thinner.points.isEmpty)
        XCTAssertEqual(thinner.distance, 0)
    }

    func testThinnerCapsTheCountAndKeepsTheEnds() {
        var thinner = TrackThinner(spacing: 4.99, limit: 100)
        for step in 0...1000 {
            thinner.add(east(Double(step) * 10))
        }
        XCTAssertLessThanOrEqual(thinner.points.count, 100)
        XCTAssertGreaterThan(thinner.points.count, 40)
        XCTAssertEqual(thinner.points.first, origin)
        // The distance is the whole drive, not the cut-down track's.
        XCTAssertEqual(thinner.distance, 10_000, accuracy: 1e-3)
        XCTAssertEqual(TrackMath.length(thinner.points), TrackMath.distance(origin, thinner.points.last!), accuracy: 1e-3)
        XCTAssertGreaterThan(thinner.spacing, 5)
    }

    func testFilesSitBesideTheCapture() {
        let csv = URL(fileURLWithPath: "/tmp/captures/2026-12-05/drive-1340.csv")
        XCTAssertEqual(TrackLogFormat.url(beside: csv, kind: .gps).path, "/tmp/captures/2026-12-05/drive-1340.gps.csv")
        XCTAssertEqual(TrackLogFormat.url(beside: csv, kind: .motion).path, "/tmp/captures/2026-12-05/drive-1340.motion.csv")
    }

    func testHeaders() {
        XCTAssertEqual(TrackLogFormat.Kind.gps.header, "time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m\n")
        XCTAssertEqual(TrackLogFormat.Kind.motion.header, "time,elapsed_s,g_long,g_lat,pitch_deg,roll_deg\n")
    }

    func testGPSRowWithEverythingAndWithGaps() {
        let fix = GPSFix(time: start, point: TrackPoint(latitude: 12.3456784, longitude: -98.7654321),
                         speed: 13.4123, course: 271.54, altitude: 1650.25, accuracy: 4.8)
        XCTAssertEqual(TrackLogFormat.line(fix, elapsed: 1.23456, timeZone: denver),
                       "2026-12-05T13:40:02.512000-07:00,1.235,12.345678,-98.765432,13.41,271.5,1650.2,4.8\n")

        let bare = GPSFix(time: start, point: TrackPoint(latitude: 1, longitude: 2), altitude: .nan)
        XCTAssertEqual(TrackLogFormat.line(bare, elapsed: -1, timeZone: denver),
                       "2026-12-05T13:40:02.512000-07:00,0.000,1.000000,2.000000,,,,\n")
    }

    func testMotionRow() {
        let sample = MotionSample(time: start, reading: MotionReading(gLong: -0.45678, gLat: 0.1234, pitch: 2.06, roll: -0.44))
        XCTAssertEqual(TrackLogFormat.line(sample, elapsed: 0.1, timeZone: denver),
                       "2026-12-05T13:40:02.512000-07:00,0.100,-0.457,0.123,2.1,-0.4\n")
    }

    func testWriterPutsRowsOnDiskAsTheyComeAndNeverGoesBack() throws {
        let csv = try scratch().appendingPathComponent("drive.csv")
        let writer = try TrackLogWriter(beside: csv, kind: .gps, started: start, timeZone: denver)
        try writer.write(GPSFix(time: start.addingTimeInterval(1), point: origin, speed: 3))
        // Read before the writer is closed: the row is already there.
        let early = try String(contentsOf: writer.url, encoding: .utf8)
        XCTAssertEqual(early.components(separatedBy: "\n").count, 3)
        // Stamped earlier than the row before: elapsed holds still.
        try writer.write(GPSFix(time: start.addingTimeInterval(0.5), point: origin))
        try writer.write(GPSFix(time: start.addingTimeInterval(2.0004), point: origin))
        writer.close()
        writer.close()

        let lines = try String(contentsOf: csv.deletingLastPathComponent().appendingPathComponent("drive.gps.csv"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], "time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m")
        let elapsed = lines.dropFirst().map { $0.split(separator: ",", omittingEmptySubsequences: false)[1] }
        XCTAssertEqual(elapsed, ["1.000", "1.000", "2.000"])
        XCTAssertEqual(writer.rows, 3)
        XCTAssertThrowsError(try writer.write(GPSFix(time: start, point: origin)))
    }

    func testMotionWriterTakesOnlyMotion() throws {
        let csv = try scratch().appendingPathComponent("drive.csv")
        let writer = try TrackLogWriter(beside: csv, kind: .motion, started: start, timeZone: denver)
        XCTAssertThrowsError(try writer.write(GPSFix(time: start, point: origin)))
        try writer.write(MotionSample(time: start.addingTimeInterval(0.1), reading: MotionReading(gLong: 0.2, gLat: 0, pitch: 0, roll: 0)))
        writer.close()
        let text = try String(contentsOf: writer.url, encoding: .utf8)
        XCTAssertEqual(text, "time,elapsed_s,g_long,g_lat,pitch_deg,roll_deg\n2026-12-05T13:40:02.612000-07:00,0.100,0.200,0.000,0.0,0.0\n")
    }
}
