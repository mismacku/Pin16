import XCTest
@testable import OBDCore

final class DriveSummaryFormatTests: XCTestCase {

    func testValuesCarryTheirUnitsAndDecimals() {
        XCTAssertEqual(DriveSummaryFormat.miles(14.62), "14.6 mi")
        XCTAssertEqual(DriveSummaryFormat.mpg(15.06), "15.1 mpg")
        XCTAssertEqual(DriveSummaryFormat.gallons(0.968), "0.97 gal")
        XCTAssertEqual(DriveSummaryFormat.mph(68.4), "68 mph")
        XCTAssertEqual(DriveSummaryFormat.value(5180, unit: "rpm"), "5,180 rpm")
        XCTAssertEqual(DriveSummaryFormat.value(195.6, unit: "°F"), "196 °F")
        XCTAssertEqual(DriveSummaryFormat.value(6.84, unit: "psi"), "6.8 psi")
        XCTAssertEqual(DriveSummaryFormat.value(14.26, unit: "V"), "14.3 V")
    }

    func testMissingValuesAreADashAndNeverZero() {
        XCTAssertEqual(DriveSummaryFormat.miles(nil), DriveSummaryFormat.none)
        XCTAssertEqual(DriveSummaryFormat.mpg(nil), DriveSummaryFormat.none)
        XCTAssertEqual(DriveSummaryFormat.duration(nil), DriveSummaryFormat.none)
        XCTAssertEqual(DriveSummaryFormat.share(10, of: 0), DriveSummaryFormat.none)
        XCTAssertEqual(DriveSummaryFormat.speedCheck(nil), DriveSummaryFormat.none)
    }

    func testTimes() {
        XCTAssertEqual(DriveSummaryFormat.duration(1838), "30:38")
        XCTAssertEqual(DriveSummaryFormat.duration(3723), "1:02:03")
        XCTAssertEqual(DriveSummaryFormat.moment(742.6), "12:22")
        XCTAssertEqual(DriveSummaryFormat.share(311, of: 1838), "17%")
    }

    func testSpeedCheckSaysWhichWayTheTruckReads() {
        XCTAssertEqual(DriveSummaryFormat.speedCheck(0.95), "reads 5% low")
        XCTAssertEqual(DriveSummaryFormat.speedCheck(1.02), "reads 2% high")
        XCTAssertEqual(DriveSummaryFormat.speedCheck(1.003), "matches GPS")
    }

    func testPlaces() {
        let bit = DriveSummary.SwitchBit(block: "2125", byte: 2, mask: 1, onAtStart: false, changes: 2,
                                         firstChangeAt: 410, secondsOn: 95.5, reads: 214)
        XCTAssertEqual(DriveSummaryFormat.place(of: bit), "2125 byte 2 bit 0x01")
        XCTAssertEqual(DriveSummaryFormat.place(of: DriveSummary.Trim(bank: 1, kind: .long, percent: 2, seconds: 10)), "whole drive")
        XCTAssertEqual(DriveSummaryFormat.grouped(1234567), "1,234,567")
        XCTAssertEqual(DriveSummaryFormat.grouped(-5180), "-5,180")
        XCTAssertEqual(DriveSummaryFormat.grouped(999), "999")
    }

    func testListsAndCounts() {
        XCTAssertEqual(DriveSummaryFormat.list([]), "")
        XCTAssertEqual(DriveSummaryFormat.list(["2"]), "2")
        XCTAssertEqual(DriveSummaryFormat.list(["2", "5"]), "2 and 5")
        XCTAssertEqual(DriveSummaryFormat.list(["1", "2", "6"]), "1, 2 and 6")
        XCTAssertEqual(DriveSummaryFormat.count(3), "3")
        XCTAssertEqual(DriveSummaryFormat.count(2.5), "2.5")
        XCTAssertEqual(DriveSummaryFormat.count(0), "0")
    }

    func testTheSampleSurvivesBeingSavedAndReadBack() throws {
        let sample = DriveSummary.sample
        let back = try DriveSummary(data: sample.encoded())
        XCTAssertEqual(back, sample)
        XCTAssertEqual(back.version, DriveSummary.currentVersion)
    }

    func testASummaryFromAnOlderVersionIsNotUsed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let csv = folder.appendingPathComponent("drive-0815.csv")
        var sample = DriveSummary.sample
        try sample.save(beside: csv)
        XCTAssertEqual(DriveSummary.url(beside: csv).lastPathComponent, "drive-0815.summary.json")
        XCTAssertEqual(DriveSummary.saved(beside: csv), sample)
        sample.version = DriveSummary.currentVersion - 1
        try sample.save(beside: csv)
        XCTAssertNil(DriveSummary.saved(beside: csv))
    }
}
