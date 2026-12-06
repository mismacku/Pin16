import XCTest
@testable import OBDCore

final class ReportPageTests: XCTestCase {

    /// Earlier drives made from the sample, each a little different.
    static func earlierDrives(_ count: Int) -> [DriveSummary] {
        (0..<count).map { (index: Int) -> DriveSummary in
            var drive = DriveSummary.sample
            drive.name = "drive-earlier-\(index)"
            drive.mpg = 14.0 + Double(index) * 0.6
            let step = Double(index)
            for position in drive.extremes.indices {
                switch drive.extremes[position].field {
                case "coolant": drive.extremes[position].highest = 190 + step * 2
                case "iat": drive.extremes[position].highest = 80 + step * 7
                case "atf_temp": drive.extremes[position].highest = 160 + step * 5
                case "boost": drive.extremes[position].highest = 6.0 + step * 0.3
                default: break
                }
            }
            for position in drive.trims.indices where drive.trims[position].kind == .long {
                drive.trims[position].percent = 1.0 + step * 0.4 + Double(drive.trims[position].bank) * 0.5
            }
            return drive
        }
    }

    func testSampleFiguresAppearAsTheSummaryFormatWordsThem() {
        let summary = DriveSummary.sample
        let page = ReportPage.html(summary: summary)
        let expected = [
            DriveSummaryFormat.miles(summary.miles),
            DriveSummaryFormat.mpg(summary.mpg),
            DriveSummaryFormat.gallons(summary.gallons),
            DriveSummaryFormat.duration(summary.movingSeconds),
            DriveSummaryFormat.duration(summary.seconds),
            DriveSummaryFormat.mph(summary.topMph),
            DriveSummaryFormat.value(5180, unit: "rpm"),
            DriveSummaryFormat.value(196, unit: "°F"),
            DriveSummaryFormat.value(6.8, unit: "psi"),
            DriveSummaryFormat.moment(742.6),
            DriveSummaryFormat.percent(11.7),
            // The switches are a table under each block: the block once, then byte and bit.
            "<span class=\"place\">2125</span>",
            "<td class=\"place\">2, 0x01</td>",
            DriveSummaryFormat.place(of: summary.trimsOutOfRange[0]),
            DriveSummaryFormat.speedCheck(summary.speedOverGPS),
            "302 hp",
            "331 lb-ft",
            "Saturday, November 14, 2026 at 8:15 AM",
        ]
        for text in expected {
            XCTAssertTrue(page.contains(text), "missing \(text)")
        }
        XCTAssertTrue(page.contains("▲ Caution"))
        XCTAssertTrue(page.contains("estimated"))
    }

    func testDataIsEscaped() {
        var summary = DriveSummary(name: "<b>drive</b>", seconds: 60, rows: 60)
        summary.madeBy = "\"made\" & <i>by</i>"
        summary.stoppedBy = "<script>x</script>"
        summary.extremes = [DriveSummary.Extreme(field: "x", title: "<img src=x>", unit: "°F",
                                                 lowest: 1, highest: 2, lowestAt: 0, highestAt: 1)]
        let page = ReportPage.html(summary: summary, notes: "<script>alert(1)</script>\n- <a href=\"x\">link</a>\n## <h1>big</h1>")
        XCTAssertFalse(page.contains("<b>drive</b>"))
        XCTAssertTrue(page.contains("&lt;b&gt;drive&lt;/b&gt;"))
        XCTAssertFalse(page.contains("<i>by</i>"))
        XCTAssertTrue(page.contains("&quot;made&quot; &amp; &lt;i&gt;by&lt;/i&gt;"))
        XCTAssertFalse(page.contains("<img"))
        XCTAssertFalse(page.contains("<a "))
        XCTAssertFalse(page.contains("<h1>big"))
        XCTAssertTrue(page.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        XCTAssertFalse(page.lowercased().contains("<script"))
    }

    func testNothingIsFetchedAndNothingRuns() {
        let page = ReportPage.html(summary: .sample, notes: "Went fine.", earlier: Self.earlierDrives(4))
        let lower = page.lowercased()
        XCTAssertFalse(lower.contains("<script"))
        XCTAssertFalse(lower.contains("http://"))
        XCTAssertFalse(lower.contains("https://"))
        XCTAssertFalse(lower.contains("src="))
        XCTAssertFalse(lower.contains("@import"))
        XCTAssertFalse(lower.contains("url("))
        XCTAssertTrue(page.contains("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"))
        XCTAssertTrue(page.contains("prefers-color-scheme:dark"))
    }

    func testNotesBecomeParagraphsAListAndHeadings() {
        let notes = "First line\nsame paragraph.\n\n## What stood out\n- one\n- two\nAfter the list.\n**not bold**"
        let html = ReportPageMarkup.notes(notes)
        XCTAssertEqual(html, "<p>First line same paragraph.</p>\n<h3>What stood out</h3>\n<ul><li>one</li><li>two</li></ul>\n<p>After the list. **not bold**</p>\n")
        let page = ReportPage.html(summary: .sample, notes: notes)
        XCTAssertTrue(page.contains("<h2>Notes</h2>"))
        XCTAssertTrue(page.contains("<ul><li>one</li><li>two</li></ul>"))
    }

    func testANearlyEmptySummaryLeavesOutEveryOptionalSection() {
        let page = ReportPage.html(summary: DriveSummary(name: "drive-0001", seconds: 0, rows: 0), notes: "  \n ")
        for title in ReportPageSections.optionalTitles {
            XCTAssertFalse(page.contains("<h2>" + title + "</h2>"), title)
        }
        XCTAssertFalse(page.contains("class=\"tiles\""))
        XCTAssertTrue(page.contains("<h1>drive-0001</h1>"))
        XCTAssertTrue(page.contains("<h2>How it was recorded</h2>"))
        XCTAssertFalse(page.contains("<svg"))
    }

    func testTheSampleShowsEveryOptionalSection() {
        let page = ReportPage.html(summary: .sample, notes: "Fine.", earlier: Self.earlierDrives(3))
        for title in ReportPageSections.optionalTitles {
            XCTAssertTrue(page.contains("<h2>" + title + "</h2>"), title)
        }
    }

    func testComparisonNeedsEarlierDrivesAndSaysWhenTheyAreFew() {
        let none = ReportPage.html(summary: .sample)
        XCTAssertFalse(none.contains("Compared with earlier drives"))

        let few = ReportPage.html(summary: .sample, earlier: Self.earlierDrives(2))
        XCTAssertTrue(few.contains("<h2>Compared with earlier drives</h2>"))
        XCTAssertTrue(few.contains("too few to say what is usual"))
        XCTAssertTrue(few.contains("from 2 earlier drives"))

        let enough = ReportPage.html(summary: .sample, earlier: Self.earlierDrives(4))
        XCTAssertTrue(enough.contains("<h2>Compared with earlier drives</h2>"))
        XCTAssertFalse(enough.contains("too few to say what is usual"))
        XCTAssertTrue(enough.contains("from 4 earlier drives"))
    }

    func testOnlyEarlierDrivesThatHaveTheNumberCount() {
        var bare = DriveSummary(name: "old", seconds: 10, rows: 10)
        bare.mpg = nil
        let earlier = Self.earlierDrives(3) + [bare]
        let rows = ReportPageComparison.rows(summary: .sample, earlier: earlier)
        let mpg = rows.first { (row: ReportPageComparison.Row) -> Bool in row.metric == .mpg }
        XCTAssertEqual(mpg?.earlier.count, 3)
        XCTAssertEqual(mpg?.usual ?? 0, 14.6, accuracy: 0.0001)
        let coolant = rows.first { (row: ReportPageComparison.Row) -> Bool in row.metric == .coolant }
        XCTAssertEqual(coolant?.this, 196)
        XCTAssertEqual(coolant?.usual, 192)
    }

    func testMedian() {
        XCTAssertNil(ReportPageComparison.median([]))
        XCTAssertEqual(ReportPageComparison.median([3, 1, 2]), 2)
        XCTAssertEqual(ReportPageComparison.median([4, 1, 3, 2]), 2.5)
    }

    func testTheSameInputsGiveTheSamePage() {
        let earlier = Self.earlierDrives(3)
        let first = ReportPage.html(summary: .sample, notes: "Notes.", earlier: earlier)
        let second = ReportPage.html(summary: .sample, notes: "Notes.", earlier: earlier)
        XCTAssertEqual(first, second)
    }

    func testAGapBreaksTheLine() {
        let path = ReportPageCharts.linePath(values: [10, 20, nil, nil, 30, 40], lowest: 10, highest: 40)
        let moves = path.filter { (character: Character) -> Bool in character == "M" }.count
        let lines = path.filter { (character: Character) -> Bool in character == "L" }.count
        XCTAssertEqual(moves, 2)
        XCTAssertEqual(lines, 2)
        // The lowest value sits at the bottom of the drawing area, not at its edge, so a
        // point at the very bottom would mean a nil was drawn as zero.
        XCTAssertFalse(path.contains(" 100.0"))

        let lone = ReportPageCharts.linePath(values: [10, nil, 20, nil, 30, 31], lowest: 10, highest: 31)
        XCTAssertEqual(lone.filter { (character: Character) -> Bool in character == "M" }.count, 3)
        XCTAssertTrue(lone.contains("l0 0"))
    }

    func testATraceWithNoValuesIsLeftOut() {
        var summary = DriveSummary(name: "d", seconds: 60, rows: 60)
        summary.traces = [DriveSummary.Trace(field: "speed", title: "Speed", unit: "mph", step: 1, values: [nil, nil])]
        XCTAssertFalse(ReportPage.html(summary: summary).contains("Across the drive"))
    }

    func testStartedTime() {
        XCTAssertEqual(ReportPageMarkup.started("2026-11-14T08:15:04.118000-07:00"), "Saturday, November 14, 2026 at 8:15 AM")
        XCTAssertEqual(ReportPageMarkup.started("2026-12-06T00:05:00Z"), "Sunday, December 6, 2026 at 12:05 AM")
        XCTAssertEqual(ReportPageMarkup.started("2024-02-29T13:40:02"), "Thursday, February 29, 2024 at 1:40 PM")
        XCTAssertEqual(ReportPageMarkup.started("yesterday"), "yesterday")
        XCTAssertEqual(ReportPageMarkup.started("2026-13-01T10:00"), "2026-13-01T10:00")
    }

    func testARecordingThatDidNotFinishSaysSoNearTheTop() {
        var summary = DriveSummary.sample
        summary.finishedCleanly = false
        summary.stoppedBy = "low battery"
        let page = ReportPage.html(summary: summary)
        guard let alert = page.range(of: "did not finish cleanly"),
              let tiles = page.range(of: "class=\"tiles\"") else {
            return XCTFail("no note")
        }
        XCTAssertLessThan(alert.lowerBound, tiles.lowerBound)
        XCTAssertTrue(page.contains("stopped by low battery"))
    }

    func testTheSamplePageIsSmall() {
        let page = ReportPage.html(summary: .sample, notes: String(repeating: "A line of notes.\n", count: 40),
                                   earlier: Self.earlierDrives(30))
        XCTAssertLessThan(page.utf8.count, 150_000)
    }

    func testFileName() {
        XCTAssertEqual(ReportPage.fileName(for: "drive-0815"), "drive-0815.report.html")
    }

    func testSlowStretchesThatFollowOneAnotherAreShownAsOne() {
        func half(_ from: Double, reads: Double) -> DriveSummary.SlowStretch {
            DriveSummary.SlowStretch(from: from, seconds: 30, readsPerSecond: reads,
                                     adapterSeconds: 29, appSeconds: 1, pausedSeconds: 0)
        }
        let joined = ReportPageSections.joined([half(30, reads: 6), half(60, reads: 8), half(180, reads: 5)])
        XCTAssertEqual(joined.map(\.from), [30, 180])
        XCTAssertEqual(joined.map(\.seconds), [60, 30])
        XCTAssertEqual(joined[0].readsPerSecond, 7, accuracy: 0.001)
        XCTAssertEqual(joined[0].adapterSeconds, 58)
        XCTAssertEqual(ReportPageSections.joined([]), [])
    }

    func testAQuoteJoinedToACombiningMarkIsStillEscaped() {
        // "\"" followed by U+0301 is one character, and it is not equal to a quote.
        // The checks below look at scalars, because a search by character would miss it
        // for the same reason the escaping once did.
        let sly = "a\"\u{0301} onmouseover=x"
        let escaped = ReportPageMarkup.escape(sly)
        XCTAssertFalse(escaped.unicodeScalars.contains("\""))
        XCTAssertEqual(Array(escaped.unicodeScalars), Array("a&quot;\u{0301} onmouseover=x".unicodeScalars))
        XCTAssertEqual(Array(ReportPageMarkup.escape("<\u{0301}&\u{0301}'\u{0301}>").unicodeScalars),
                       Array("&lt;\u{0301}&amp;\u{0301}&#39;\u{0301}&gt;".unicodeScalars))

        var summary = DriveSummary.sample
        summary.traces[0].title = sly
        summary.extremes[0].title = sly
        let scalars = Array(ReportPage.html(summary: summary, notes: sly, earlier: []).unicodeScalars)
        for index in scalars.indices.dropFirst() where scalars[index] == "\u{0301}" {
            XCTAssertNotEqual(scalars[index - 1], "\"", "a raw quote reached the page before a combining mark")
        }
        XCTAssertTrue(scalars.contains("\u{0301}"), "the text itself should still be on the page")
    }
}
