import XCTest
@testable import OBDCore

final class ReportPageMisfiresTests: XCTestCase {

    private typealias F = DriveSummaryFormat

    /// The page's misfire section alone, or nil when it has none.
    private func section(_ summary: DriveSummary) -> String? {
        let page = ReportPage.html(summary: summary)
        guard let start = page.range(of: "<section id=\"misfires\">") else { return nil }
        guard let end = page.range(of: "</section>", range: start.upperBound..<page.endIndex) else { return nil }
        return String(page[start.lowerBound..<end.upperBound])
    }

    private func summary(_ misfires: DriveSummary.Misfires?) -> DriveSummary {
        var summary = DriveSummary(name: "drive-0001", seconds: 900, rows: 6000)
        summary.misfires = misfires
        return summary
    }

    func testTheSampleShowsItsMisfires() throws {
        let page = ReportPage.html(summary: .sample, earlier: ReportPageTests.earlierDrives(3))
        let html = try XCTUnwrap(section(.sample))
        XCTAssertTrue(html.contains("<h2>Misfires</h2>"))
        XCTAssertTrue(html.contains("<p>3 counted this drive: 1 before the recording began and 2 during it.</p>"))
        // The cylinders across, all of them together last, and the counts down.
        XCTAssertTrue(html.contains("<tr><th>Cylinder</th><th>1</th><th>2</th><th>3</th><th>4</th><th>5</th><th>6</th><th>All</th></tr>"))
        XCTAssertTrue(html.contains("<tr><td class=\"dim\">Before the recording</td><td>0</td><td>1</td><td>0</td><td>0</td><td>0</td><td>0</td><td>1</td></tr>"))
        XCTAssertTrue(html.contains("<tr><td class=\"dim\">During it</td><td>0</td><td>0</td><td>0</td><td>0</td><td>2</td><td>0</td><td>2</td></tr>"))
        XCTAssertTrue(html.contains("<tr><td class=\"dim\">This drive</td><td>0</td><td>1</td><td>0</td><td>0</td><td>2</td><td>0</td><td>3</td></tr>"))
        XCTAssertTrue(html.contains("<tr><td class=\"dim\">Ten-drive average</td><td>0</td><td>0</td><td>0</td><td>0</td><td>0</td><td>0</td><td>0</td></tr>"))
        // The window as the page's other times, and what the truck was doing.
        XCTAssertTrue(html.contains("<span class=\"name\">Between " + F.moment(736.4) + " and " + F.moment(746.1) + "</span>"))
        XCTAssertTrue(html.contains("<dt>Counted</dt><dd>2 on cylinder 5</dd>"))
        XCTAssertTrue(html.contains("<dd>31 to 66 mph</dd>"))
        XCTAssertTrue(html.contains("<dd>3,080 to 5,180 rpm</dd>"))
        XCTAssertTrue(html.contains("<dt>Gears</dt><dd>2nd, 3rd</dd>"))
        XCTAssertTrue(html.contains("<dt>Highest load</dt><dd>100.0%</dd>"))
        XCTAssertTrue(html.contains("<dt>Highest boost, estimated</dt><dd>6.8 psi</dd>"))
        XCTAssertFalse(html.contains("misfires_"))

        // After the comparison with earlier drives, before the peaks.
        let compared = try XCTUnwrap(page.range(of: "<h2>Compared with earlier drives</h2>"))
        let misfires = try XCTUnwrap(page.range(of: "<h2>Misfires</h2>"))
        let peaks = try XCTUnwrap(page.range(of: "<h2>Peaks</h2>"))
        XCTAssertLessThan(compared.lowerBound, misfires.lowerBound)
        XCTAssertLessThan(misfires.lowerBound, peaks.lowerBound)
    }

    func testNoSectionWithoutTheMonitor() {
        XCTAssertNil(section(summary(nil)))
        XCTAssertFalse(ReportPage.html(summary: summary(nil)).contains("Misfires"))
    }

    func testNoneCounted() throws {
        let cylinders = (1...6).map { (number: Int) -> DriveSummary.Misfires.Cylinder in
            DriveSummary.Misfires.Cylinder(number: number, atStart: 0, atEnd: 0, tenDriveAverage: 0)
        }
        let html = try XCTUnwrap(section(summary(DriveSummary.Misfires(atStart: 0, atEnd: 0, tenDriveAverage: 0, cylinders: cylinders))))
        XCTAssertTrue(html.contains("<p>None counted this drive.</p>"))
        XCTAssertFalse(html.contains("<table"), "a table of zeros says nothing the sentence has not")
        XCTAssertFalse(html.lowercased().contains("ten-drive average"), "nothing on the page shows it")
        XCTAssertFalse(html.contains("When they were counted"))
    }

    func testCountedOnlyDuringTheRecording() throws {
        var added = DriveSummary.Misfires.Added(cylinder: 0, count: 1, seconds: 200.2, since: 190.5)
        added.mphLowest = 40.2
        added.mphHighest = 40.4
        added.gears = [4]
        let misfires = DriveSummary.Misfires(atStart: 0, atEnd: 1, added: [added])
        let html = try XCTUnwrap(section(summary(misfires)))
        XCTAssertTrue(html.contains("<p>1 counted this drive, during the recording.</p>"))
        // Nothing before the recording: this drive's count is the count during it.
        XCTAssertTrue(html.contains("<tr><th>Cylinder</th><th>All</th></tr>"))
        XCTAssertTrue(html.contains("<tr><td class=\"dim\">This drive</td><td>1</td></tr>"))
        XCTAssertFalse(html.contains("Before the recording"))
        XCTAssertFalse(html.contains("Ten-drive average"))
        XCTAssertTrue(html.contains("Between " + F.moment(190.5) + " and " + F.moment(200.2)))
        XCTAssertTrue(html.contains("<dt>Counted</dt><dd>1, cylinder unknown</dd>"))
        XCTAssertTrue(html.contains("<dt>Speed</dt><dd>40 mph</dd>"))
        XCTAssertTrue(html.contains("<dt>Gear</dt><dd>4th</dd>"))
        XCTAssertFalse(html.contains("Engine speed"), "a value the summary does not have is left out")
    }

    func testGearsLowestFirstAndNoBoostForVacuum() throws {
        var added = DriveSummary.Misfires.Added(cylinder: 2, count: 1, seconds: 80, since: 70)
        added.gears = [3, 1, 2]
        added.loadHighest = 41
        added.boostHighestPsi = -3.2
        var html = try XCTUnwrap(section(summary(DriveSummary.Misfires(atStart: 0, atEnd: 1, added: [added]))))
        XCTAssertTrue(html.contains("<dt>Gears</dt><dd>1st, 2nd, 3rd</dd>"))
        XCTAssertFalse(html.contains("boost"))
        added.boostHighestPsi = 0
        html = try XCTUnwrap(section(summary(DriveSummary.Misfires(atStart: 0, atEnd: 1, added: [added]))))
        XCTAssertFalse(html.contains("boost"))
        added.boostHighestPsi = 0.4
        html = try XCTUnwrap(section(summary(DriveSummary.Misfires(atStart: 0, atEnd: 1, added: [added]))))
        XCTAssertTrue(html.contains("<dt>Highest boost, estimated</dt><dd>0.4 psi</dd>"))
    }

    func testTheSentence() {
        XCTAssertEqual(ReportPageMisfires.sentence(DriveSummary.Misfires(atStart: 0, atEnd: 0)), "None counted this drive.")
        XCTAssertEqual(ReportPageMisfires.sentence(DriveSummary.Misfires(atStart: 2, atEnd: 2)),
                       "2 counted this drive, all before the recording began.")
        XCTAssertEqual(ReportPageMisfires.sentence(DriveSummary.Misfires(atStart: 1, atEnd: 1)),
                       "1 counted this drive, before the recording began.")
        XCTAssertEqual(ReportPageMisfires.sentence(DriveSummary.Misfires(atStart: 0, atEnd: 4)),
                       "4 counted this drive, all during the recording.")
        XCTAssertEqual(ReportPageMisfires.sentence(DriveSummary.Misfires(atStart: 3, atEnd: 8)),
                       "8 counted this drive: 3 before the recording began and 5 during it.")
    }

    // MARK: Compared with earlier drives

    func testMisfiresAreComparedWhereBothHaveThem() throws {
        let earlier = ReportPageTests.earlierDrives(4).enumerated().map { (offset: Int, drive: DriveSummary) -> DriveSummary in
            var drive = drive
            drive.misfires?.atEnd = offset
            return drive
        }
        let rows = ReportPageComparison.rows(summary: .sample, earlier: earlier)
        let row = try XCTUnwrap(rows.first { (row: ReportPageComparison.Row) -> Bool in row.metric == .misfires })
        XCTAssertEqual(row.this, 3)
        XCTAssertEqual(row.earlier, [0, 1, 2, 3])
        XCTAssertEqual(row.usual, 1.5)
        XCTAssertEqual(row.metric.text(row.usual), "1.5")
        let page = ReportPage.html(summary: .sample, earlier: earlier)
        XCTAssertTrue(page.contains("<span class=\"name\">Misfires counted</span>"))
        XCTAssertTrue(page.contains("Usual 1.5, from 4 earlier drives"))
    }

    func testMisfiresAreNotComparedWithDrivesWithoutThem() throws {
        let without = ReportPageTests.earlierDrives(3).map { (drive: DriveSummary) -> DriveSummary in
            var drive = drive
            drive.misfires = nil
            return drive
        }
        let rows = ReportPageComparison.rows(summary: .sample, earlier: without)
        XCTAssertFalse(rows.isEmpty)
        XCTAssertFalse(rows.contains { (row: ReportPageComparison.Row) -> Bool in row.metric == .misfires })

        // Only the earlier drives that have them count.
        let some = without + ReportPageTests.earlierDrives(1)
        let row = try XCTUnwrap(ReportPageComparison.rows(summary: .sample, earlier: some).first {
            (row: ReportPageComparison.Row) -> Bool in row.metric == .misfires
        })
        XCTAssertEqual(row.earlier.count, 1)

        var this = DriveSummary.sample
        this.misfires = nil
        XCTAssertFalse(ReportPageComparison.rows(summary: this, earlier: ReportPageTests.earlierDrives(3)).contains {
            (row: ReportPageComparison.Row) -> Bool in row.metric == .misfires
        })
        XCTAssertFalse(ReportPage.html(summary: this, earlier: ReportPageTests.earlierDrives(3)).contains("Misfires counted"))
    }
}
