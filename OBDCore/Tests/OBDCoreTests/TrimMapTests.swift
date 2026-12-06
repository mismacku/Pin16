import XCTest
@testable import OBDCore

final class TrimMapTests: XCTestCase {

    /// A warm, running moment at `rpm` and `load` with both banks' trims.
    private func moment(rpm: Double = 2000, load: Double = 35, coolant: Double = 90,
                        long1: Double? = -4, short1: Double? = 1,
                        long2: Double? = -5, short2: Double? = 2) -> [String: Double] {
        var values: [String: Double] = ["rpm": rpm, "load": load, "coolant": coolant]
        values["trim_b1"] = long1
        values["short_trim_b1"] = short1
        values["trim_b2"] = long2
        values["short_trim_b2"] = short2
        return values
    }

    // MARK: Bands

    func testTheGridIsTwelveColumnsOfRPMByTenRowsOfLoad() {
        XCTAssertEqual(TrimMap.columnCount, 12)
        XCTAssertEqual(TrimMap.rowCount, 10)
        XCTAssertEqual(TrimMap.rpmEdges.first, 500)
        XCTAssertEqual(TrimMap.rpmEdges.last, 6000)
        XCTAssertEqual(TrimMap.loadEdges.first, 0)
        XCTAssertEqual(TrimMap.loadEdges.last, 90)
    }

    func testValuesFallInTheBandWhoseLowerEdgeTheyReach() {
        XCTAssertEqual(TrimMap.column(rpm: 450), 0)
        XCTAssertEqual(TrimMap.column(rpm: 999.9), 0)
        XCTAssertEqual(TrimMap.column(rpm: 1000), 1)
        XCTAssertEqual(TrimMap.column(rpm: 2055), 3)
        XCTAssertEqual(TrimMap.column(rpm: 5999), 10)
        XCTAssertEqual(TrimMap.column(rpm: 6000), 11)
        XCTAssertEqual(TrimMap.column(rpm: 7200), 11)

        XCTAssertEqual(TrimMap.row(load: 0), 0)
        XCTAssertEqual(TrimMap.row(load: 9.99), 0)
        XCTAssertEqual(TrimMap.row(load: 10), 1)
        XCTAssertEqual(TrimMap.row(load: 89.9), 8)
        XCTAssertEqual(TrimMap.row(load: 90), 9)
        XCTAssertEqual(TrimMap.row(load: 100), 9)
    }

    func testBandsInWords() {
        XCTAssertEqual(TrimMap.rpmText(column: 3), "2,000–2,500 rpm")
        XCTAssertEqual(TrimMap.rpmText(column: 0), "500–1,000 rpm")
        XCTAssertEqual(TrimMap.rpmText(column: 11), "6,000 rpm and up")
        XCTAssertEqual(TrimMap.loadText(row: 3), "30–40% load")
        XCTAssertEqual(TrimMap.loadText(row: 9), "90–100% load")
        XCTAssertEqual(TrimMap.rpmLabel(column: 0), "0.5")
        XCTAssertEqual(TrimMap.rpmLabel(column: 1), "1")
        XCTAssertEqual(TrimMap.rpmLabel(column: 11), "6")
    }

    func testTrimsAndTimesInWords() {
        XCTAssertEqual(TrimMap.text(percent: 2.34), "+2.3%")
        XCTAssertEqual(TrimMap.text(percent: -4.6875), "-4.7%")
        XCTAssertEqual(TrimMap.text(percent: -0.04), "0.0%")
        XCTAssertEqual(TrimMap.text(percent: 0), "0.0%")
        XCTAssertEqual(TrimMap.text(seconds: 42.7), "42 s")
        XCTAssertEqual(TrimMap.text(seconds: 150), "3 min")
        XCTAssertEqual(TrimMap.text(seconds: 5400), "1.5 h")
    }

    func testColourStrengthGrowsWithTheTrimToFullAtFifteenPercent() {
        XCTAssertEqual(TrimMap.strength(percent: 0), 0)
        XCTAssertEqual(TrimMap.strength(percent: 7.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TrimMap.strength(percent: -7.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TrimMap.strength(percent: 15), 1)
        XCTAssertEqual(TrimMap.strength(percent: -25), 1)
        XCTAssertEqual(TrimMap.strength(percent: .nan), 0)
    }

    // MARK: Adding

    func testACellAveragesItsTrimsByTime() throws {
        var map = TrimMap()
        XCTAssertTrue(map.add(values: moment(long1: -4, short1: 2), seconds: 3))
        XCTAssertTrue(map.add(values: moment(long1: 4, short1: -2), seconds: 1))
        let place = TrimMap.Place(column: 3, row: 3)

        let long = try XCTUnwrap(map.average(at: place, bank: .one, kind: .long))
        XCTAssertEqual(long.percent, -2, accuracy: 1e-9)
        XCTAssertEqual(long.seconds, 4, accuracy: 1e-9)
        XCTAssertEqual(map.average(at: place, bank: .one, kind: .short)?.percent ?? .nan, 1, accuracy: 1e-9)
        XCTAssertEqual(map.average(at: place, bank: .one, kind: .total)?.percent ?? .nan, -1, accuracy: 1e-9)
        XCTAssertEqual(map.cell(at: place).seconds, 4, accuracy: 1e-9)
        XCTAssertEqual(map.totalSeconds, 4, accuracy: 1e-9)

        // Both banks: bank 2 is -5 long and +2 short throughout.
        XCTAssertEqual(map.average(at: place, bank: .two, kind: .total)?.percent ?? .nan, -3, accuracy: 1e-9)
        XCTAssertEqual(map.average(at: place, bank: .both, kind: .long)?.percent ?? .nan, -3.5, accuracy: 1e-9)

        // Elsewhere there is nothing.
        XCTAssertNil(map.average(at: TrimMap.Place(column: 0, row: 0), bank: .one, kind: .long))
        XCTAssertNil(map.average(at: TrimMap.Place(column: 40, row: 0), bank: .one, kind: .long))
    }

    func testTheOverallAverageIsWeightedByTime() throws {
        var map = TrimMap()
        map.add(values: moment(rpm: 2000, long1: -4), seconds: 3)
        map.add(values: moment(rpm: 5000, load: 95, long1: 4), seconds: 1)
        let overall = try XCTUnwrap(map.overall(bank: .one, kind: .long))
        XCTAssertEqual(overall.percent, -2, accuracy: 1e-9)
        XCTAssertEqual(overall.seconds, 4, accuracy: 1e-9)
        XCTAssertNil(TrimMap().overall(bank: .both, kind: .total))
    }

    func testOnlyAWarmRunningEngineCounts() {
        var map = TrimMap()
        XCTAssertFalse(map.add(values: moment(coolant: 69), seconds: 1), "cold")
        XCTAssertFalse(map.add(values: moment(rpm: 399), seconds: 1), "not running")
        var noCoolant = moment()
        noCoolant["coolant"] = nil
        XCTAssertFalse(map.add(values: noCoolant, seconds: 1))
        var noLoad = moment()
        noLoad["load"] = nil
        XCTAssertFalse(map.add(values: noLoad, seconds: 1))
        XCTAssertFalse(map.add(values: moment(long1: nil, short1: nil, long2: nil, short2: nil), seconds: 1))
        XCTAssertFalse(map.add(values: moment(), seconds: 0))
        XCTAssertTrue(map.isEmpty)

        XCTAssertTrue(map.add(values: moment(rpm: 400, coolant: 70), seconds: 1))
        XCTAssertEqual(map.totalSeconds, 1)
    }

    func testAMissingBankCountsOnlyForTheOther() throws {
        var map = TrimMap()
        map.add(values: moment(long2: nil, short2: nil), seconds: 2)
        let place = TrimMap.Place(column: 3, row: 3)
        XCTAssertNil(map.average(at: place, bank: .two, kind: .long))
        XCTAssertEqual(map.average(at: place, bank: .one, kind: .long)?.seconds, 2)
        XCTAssertEqual(map.average(at: place, bank: .both, kind: .long)?.percent ?? .nan, -4, accuracy: 1e-9)
        XCTAssertEqual(map.cell(at: place).seconds, 2)

        // A missing short-term trim leaves the long-term one counted.
        var noShort = TrimMap()
        noShort.add(values: moment(short1: nil, short2: nil), seconds: 2)
        XCTAssertEqual(noShort.average(at: place, bank: .one, kind: .long)?.percent ?? .nan, -4, accuracy: 1e-9)
        XCTAssertNil(noShort.average(at: place, bank: .one, kind: .short))
        XCTAssertNil(noShort.average(at: place, bank: .one, kind: .total))
    }

    // MARK: Feeding

    func testTheFeedWeighsEachMomentByTheTimeSinceTheLastAndCapsIt() {
        var map = TrimMap()
        var feed = TrimMap.Feed()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(feed.take(moment(), at: start, into: &map), 0, "the first only starts the clock")
        // A burst of updates does not add a moment more often than twice a second.
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(0.1), into: &map), 0)
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(0.3), into: &map), 0)
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(0.6), into: &map), 0.6, accuracy: 1e-6)
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(1.2), into: &map), 0.6, accuracy: 1e-6)
        // A gap is capped at one second.
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(30), into: &map), 1, accuracy: 1e-6)
        XCTAssertEqual(map.totalSeconds, 2.2, accuracy: 1e-6)

        // After a reset the next moment starts the clock again.
        feed.reset()
        XCTAssertEqual(feed.take(moment(), at: start.addingTimeInterval(31), into: &map), 0)
        XCTAssertEqual(map.totalSeconds, 2.2, accuracy: 1e-6)
    }

    // MARK: Merging and keeping

    func testMergeAddsTheDataAndKeepsTheEarlierStart() {
        let early = Date(timeIntervalSince1970: 1_000)
        let late = Date(timeIntervalSince1970: 2_000)
        var first = TrimMap(since: late)
        first.add(values: moment(long1: -4), seconds: 1)
        var second = TrimMap(since: early)
        second.add(values: moment(long1: 2), seconds: 2)
        second.add(values: moment(rpm: 5000, load: 95), seconds: 1)

        first.merge(second)
        XCTAssertEqual(first.since, early)
        XCTAssertEqual(first.totalSeconds, 4, accuracy: 1e-9)
        XCTAssertEqual(first.average(at: TrimMap.Place(column: 3, row: 3), bank: .one, kind: .long)?.percent ?? .nan, 0, accuracy: 1e-9)

        var undated = TrimMap()
        undated.merge(TrimMap(since: late))
        XCTAssertEqual(undated.since, late)
    }

    func testAMapSurvivesJSON() throws {
        var map = TrimMap(since: Date(timeIntervalSince1970: 1_796_000_000))
        map.add(values: moment(), seconds: 1.5)
        map.add(values: moment(rpm: 4800, load: 97, long1: 2.3, short1: 0, long2: nil, short2: nil), seconds: 0.5)
        let data = try JSONEncoder().encode(map)
        XCTAssertEqual(try JSONDecoder().decode(TrimMap.self, from: data), map)
    }

    func testAMapSavedWithAnotherGridStartsOver() throws {
        let json = #"{"cells":[{"seconds":1,"bank1":{"seconds":1,"long":1,"shortSeconds":0,"short":0,"longWithShort":0},"bank2":{"seconds":0,"long":0,"shortSeconds":0,"short":0,"longWithShort":0}}]}"#
        let map = try JSONDecoder().decode(TrimMap.self, from: Data(json.utf8))
        XCTAssertTrue(map.isEmpty)
        XCTAssertEqual(map.cells.count, TrimMap.columnCount * TrimMap.rowCount)
    }

    // MARK: From a recording

    func testARecordingsRowsEachStandForTheTimeToTheNextCapped() throws {
        let rules = try Rules.bundled().addingStandardFields()
        let blocks = DemoDrive.blocks(at: 4, rules: rules)
        func line(_ elapsed: Double) -> String {
            let cells = ["2103", "2101"].map { key in (blocks[key] ?? []).map { String(format: "%02X", $0) }.joined() }
            return "t,\(elapsed),\(cells.joined(separator: ","))\n"
        }
        // Rows at 0, 0.25 and 5 seconds, then 5.5: 0.25 + 1 (capped) + 0.5; the last stands for nothing.
        let csv = "time,elapsed_s,2103,2101\n" + line(0) + line(0.25) + line(5) + line(5.5)
        let reading = try CaptureReading(csv: csv)
        let map = TrimMap(reading: reading, rules: rules)
        XCTAssertEqual(map.totalSeconds, 1.75, accuracy: 1e-9)
        XCTAssertNil(map.since)
    }

    func testTheDemoDrivesMap() throws {
        let rules = try Rules.bundled().addingStandardFields()
        let reading = try DemoDrive.reading(seconds: 80, rules: rules)
        let map = TrimMap(reading: reading, rules: rules)

        // The whole drive is warm and running.
        XCTAssertGreaterThan(map.totalSeconds, 78)
        XCTAssertLessThanOrEqual(map.totalSeconds, 80)

        // The cruise: about 2,050 rpm at part load.
        let cruise = TrimMap.Place(column: TrimMap.column(rpm: 2055), row: 3)
        XCTAssertEqual(cruise.column, 3)
        XCTAssertGreaterThan(map.cell(at: cruise).seconds, 20)
        XCTAssertEqual(map.average(at: cruise, bank: .one, kind: .long)?.percent ?? .nan, -3.9, accuracy: 0.1)
        XCTAssertEqual(map.average(at: cruise, bank: .two, kind: .long)?.percent ?? .nan, -4.7, accuracy: 0.1)
        // The short-term trim hunts either side of zero.
        XCTAssertEqual(map.average(at: cruise, bank: .one, kind: .short)?.percent ?? .nan, 0, accuracy: 1)

        // Full throttle: 4,500 to 5,000 rpm at full load, open loop.
        let pull = TrimMap.Place(column: 8, row: 9)
        XCTAssertGreaterThan(map.cell(at: pull).seconds, 1)
        XCTAssertEqual(map.average(at: pull, bank: .one, kind: .long)?.percent ?? .nan, 2.3, accuracy: 0.1)
        XCTAssertEqual(map.average(at: pull, bank: .two, kind: .long)?.percent ?? .nan, 1.6, accuracy: 0.1)
        XCTAssertEqual(map.average(at: pull, bank: .both, kind: .short)?.percent ?? .nan, 0, accuracy: 1e-9)
        XCTAssertEqual(map.average(at: pull, bank: .one, kind: .total)?.percent ?? .nan, 2.3, accuracy: 0.1)
        // Every full-load cell from 4,000 to 5,500 rpm runs a little lean of zero.
        for column in 7...9 {
            let place = TrimMap.Place(column: column, row: 9)
            XCTAssertGreaterThan(map.average(at: place, bank: .one, kind: .long)?.percent ?? -1, 0, "column \(column)")
        }

        // The coast: falling through 2,000 to 2,500 rpm at low load.
        let coast = TrimMap.Place(column: 3, row: 2)
        XCTAssertGreaterThan(map.cell(at: coast).seconds, 2)
        XCTAssertEqual(map.average(at: coast, bank: .one, kind: .long)?.percent ?? .nan, -1.6, accuracy: 0.1)
        XCTAssertEqual(map.average(at: coast, bank: .two, kind: .long)?.percent ?? .nan, -2.3, accuracy: 0.1)

        // Nothing at idle or at the very top.
        XCTAssertEqual(map.cell(at: TrimMap.Place(column: 0, row: 0)).seconds, 0)
        XCTAssertEqual(map.cell(at: TrimMap.Place(column: 11, row: 9)).seconds, 0)
    }
}
