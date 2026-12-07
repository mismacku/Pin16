import XCTest
@testable import OBDCore

final class DriveSummaryCardRowsTests: XCTestCase {

    func testSampleShowsTheHeadlineFiguresInOrder() {
        let rows = DriveSummaryCardRows(summary: .sample)
        XCTAssertEqual(rows.figures.map(\.id), ["distance", "mpg", "moving", "top"])
        XCTAssertEqual(rows.figures.map(\.value), ["14.6 mi", "15.1 mpg", "25:02", "68 mph"])
        XCTAssertEqual(rows.figures[1].title, "Estimated mpg")
        XCTAssertEqual(rows.figures[1].detail, "0.97 gal used")
        XCTAssertEqual(rows.figures[2].detail, "5:11 idling")
        XCTAssertEqual(rows.figures[3].detail, "35 mph average")
    }

    func testSamplePeaksCarryTheirLevelAndSayWhatIsEstimated() {
        let rows = DriveSummaryCardRows(summary: .sample)
        XCTAssertEqual(rows.peaks.map(\.id), ["rpm", "boost", "coolant", "iat", "atf_temp", "battery"])
        XCTAssertEqual(rows.peaks[0].value, "5,180 rpm")
        XCTAssertEqual(rows.peaks[0].levelWord, "caution")
        XCTAssertEqual(rows.peaks[1].title, "Boost (estimated)")
        XCTAssertEqual(rows.peaks[1].value, "6.8 psi")
        XCTAssertNil(rows.peaks[2].levelWord)
        XCTAssertEqual(rows.peaks[2].value, "196 °F")
    }

    func testSampleNotes() {
        let rows = DriveSummaryCardRows(summary: .sample)
        XCTAssertEqual(rows.notes.map(\.id), ["trims", "pulls", "drive", "slow", "speed"])
        let place = TrimMap.rpmText(column: 3) + ", " + TrimMap.loadText(row: 2)
        XCTAssertEqual(rows.notes[0].text, "Bank 2 long +11.7% at " + place)
        XCTAssertEqual(rows.notes[0].level, .caution)
        XCTAssertEqual(rows.notes[1].title, "Pull")
        XCTAssertEqual(rows.notes[1].text, "1 at full throttle, best estimated boost 6.8 psi")
        XCTAssertEqual(rows.notes[2].title, "Four-wheel drive")
        XCTAssertEqual(rows.notes[2].text, "5:03 in 4H, 0:43 in 4L")
        XCTAssertEqual(rows.notes[3].text, "1:00, 3% of the recording; mostly waiting on the adapter")
        XCTAssertEqual(rows.notes[4].text, "Reads 5% low against GPS; 15.3 mi by GPS")
    }

    func testNothingOnTheCardNamesABlockOrAField() {
        let rows = DriveSummaryCardRows(summary: .sample)
        var texts: [String] = []
        texts += rows.figures.flatMap { [$0.title, $0.value, $0.detail ?? ""] }
        texts += rows.peaks.flatMap { [$0.title, $0.value] }
        texts += rows.notes.flatMap { [$0.title, $0.text] }
        for text in texts {
            for word in ["2101", "2103", "2125", "2185", "atf_temp", "iat", "trim_b", "0x"] {
                XCTAssertFalse(text.contains(word), "\(text) contains \(word)")
            }
        }
    }

    func testAnEmptySummaryShowsNothing() {
        let rows = DriveSummaryCardRows(summary: DriveSummary(name: "drive-0001", seconds: 600, rows: 3600))
        XCTAssertTrue(rows.isEmpty)
        XCTAssertTrue(rows.figures.isEmpty && rows.peaks.isEmpty && rows.notes.isEmpty)
    }

    func testRowsLeaveOutWhatIsMissing() {
        var summary = DriveSummary(name: "drive-0001", seconds: 600, rows: 3600)
        summary.mpg = 18.2
        summary.speedOverGPS = 1.0
        var pull = DriveSummary.Pull(start: 10, seconds: 4)
        pull.peakBoostPsi = nil
        summary.pulls = [pull, DriveSummary.Pull(start: 90, seconds: 5)]
        summary.timing = DriveSummary.Timing(readsPerSecond: 6, slowSeconds: 0, slowStretches: [])
        let rows = DriveSummaryCardRows(summary: summary)
        XCTAssertEqual(rows.figures.map(\.id), ["mpg"])
        XCTAssertNil(rows.figures[0].detail)
        XCTAssertEqual(rows.notes.map(\.id), ["pulls", "speed"])
        XCTAssertEqual(rows.notes[0].title, "Pulls")
        XCTAssertEqual(rows.notes[0].text, "2 at full throttle")
        XCTAssertEqual(rows.notes[1].text, "Matches GPS")
    }

    func testSeveralTrimPlacesAndASlowStretchNotOnTheAdapter() {
        var summary = DriveSummary(name: "drive-0001", seconds: 1000, rows: 6000)
        let trim = DriveSummary.Trim(bank: 1, kind: .short, percent: -12.04, seconds: 30,
                                     rpm: TrimMap.rpmText(column: 1), load: TrimMap.loadText(row: 1))
        summary.trimsOutOfRange = [trim, trim, trim]
        summary.timing = DriveSummary.Timing(readsPerSecond: 6, slowSeconds: 100, slowStretches: [
            DriveSummary.SlowStretch(from: 10, seconds: 100, readsPerSecond: 2, adapterSeconds: 20, appSeconds: 80, pausedSeconds: 0),
        ])
        let rows = DriveSummaryCardRows(summary: summary)
        XCTAssertTrue(rows.notes[0].text.hasPrefix("Bank 1 short -12.0% at "))
        XCTAssertTrue(rows.notes[0].text.hasSuffix(", and 2 more places"))
        XCTAssertEqual(rows.notes[1].text, "1:40, 10% of the recording")
    }
}
