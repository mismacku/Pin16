import XCTest
@testable import OBDCore

final class CapturePaceTests: XCTestCase {

    private let engine = Poll(key: "2101")!
    private let trims = Poll(key: "2103")!
    private let gear = Poll(key: "2185")!
    private let fluid = Poll(key: "2182")!
    private let cam = Poll(key: "21AD")!
    private let sensors = Poll(key: "2104")!

    private var polls: [Poll] { [engine, trims, sensors, gear, fluid, cam] }

    private func pace() -> CapturePace {
        CapturePace(polls: polls, lead: engine, quick: [trims], steady: [gear])!
    }

    /// Reads `count` blocks, answering each with its own id and the read's number, and
    /// returns what was asked for and the rows that came out.
    private func run(_ pace: inout CapturePace, reads count: Int, failing: Set<Int> = []) -> (asked: [Poll], rows: [CaptureRow]) {
        let started = Date(timeIntervalSince1970: 1_000)
        var asked: [Poll] = []
        var rows: [CaptureRow] = []
        for read in 0..<count {
            let poll = pace.wanted
            asked.append(poll)
            let reply: [UInt8]? = failing.contains(read) ? nil : [poll.id, UInt8(read % 256)]
            let time = started.addingTimeInterval(Double(read) * 0.07)
            if let row = pace.take(reply, asked: time, captureStarted: started) {
                rows.append(row)
            }
        }
        return (asked, rows)
    }

    func testItNeedsItsLeadBlockInTheCapture() {
        XCTAssertNil(CapturePace(polls: [trims, gear], lead: engine))
        XCTAssertNotNil(CapturePace(polls: [engine], lead: engine))
    }

    func testTheFirstRowIsAWholePassInColumnOrder() {
        var pace = pace()
        let (asked, rows) = run(&pace, reads: polls.count)
        XCTAssertEqual(asked, polls)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(Set(rows[0].replies.keys), Set(polls.map(\.key)))
        // Timed from its first block.
        XCTAssertEqual(rows[0].elapsed, 0, accuracy: 0.0001)
    }

    func testAfterThatTheLeadBlockTakesEveryOtherReadAndEachWritesARow() {
        var pace = pace()
        _ = run(&pace, reads: polls.count)
        let (asked, rows) = run(&pace, reads: 24)

        XCTAssertEqual(asked.filter { $0 == engine }.count, 12)
        for (index, poll) in asked.enumerated() {
            XCTAssertEqual(poll == engine, index % 2 == 0, "read \(index)")
        }
        XCTAssertEqual(rows.count, 12)
        // Every row is complete: each column has its block's latest reply.
        for row in rows {
            XCTAssertEqual(Set(row.replies.keys), Set(polls.map(\.key)))
        }
    }

    func testTheOtherReadsGoToTheQuickTheSteadyAndTheRestInTheirShares() {
        var pace = pace()
        _ = run(&pace, reads: polls.count)
        let (asked, _) = run(&pace, reads: 12 * 6)

        func count(_ poll: Poll) -> Int { asked.filter { $0 == poll }.count }
        // In each twelve: two quick, one steady, three shared by the rest.
        XCTAssertEqual(count(trims), 12)
        XCTAssertEqual(count(gear), 6)
        XCTAssertEqual(count(sensors) + count(fluid) + count(cam), 18)
        XCTAssertEqual(count(sensors), 6)
        XCTAssertEqual(count(fluid), 6)
        XCTAssertEqual(count(cam), 6)
    }

    func testARowCarriesTheLatestReplyOfEachOtherBlock() {
        var pace = pace()
        _ = run(&pace, reads: polls.count)
        let started = Date(timeIntervalSince1970: 1_000)

        // Lead, then the quick block, then the lead again.
        XCTAssertEqual(pace.wanted, engine)
        let first = pace.take([0x01, 0xAA], asked: started.addingTimeInterval(10), captureStarted: started)
        XCTAssertEqual(pace.wanted, trims)
        XCTAssertNil(pace.take([0x03, 0xBB], asked: started.addingTimeInterval(10.07), captureStarted: started))
        XCTAssertEqual(pace.wanted, engine)
        let second = pace.take([0x01, 0xCC], asked: started.addingTimeInterval(10.14), captureStarted: started)

        XCTAssertEqual(first?.replies["2101"], [0x01, 0xAA])
        XCTAssertNotEqual(first?.replies["2103"], [0x03, 0xBB])
        XCTAssertEqual(second?.replies["2101"], [0x01, 0xCC])
        XCTAssertEqual(second?.replies["2103"], [0x03, 0xBB])
        // A row is timed from its lead block's read.
        XCTAssertEqual(second?.elapsed ?? 0, 10.14, accuracy: 0.0001)
    }

    func testABlockThatStopsAnsweringIsNotCarried() {
        var pace = pace()
        _ = run(&pace, reads: polls.count)
        // Read 1 after the opening pass is the quick block's: it does not answer.
        let (asked, rows) = run(&pace, reads: 3, failing: [1])
        XCTAssertEqual(asked[1], trims)
        XCTAssertNotNil(rows[0].replies["2103"])
        XCTAssertNil(rows[1].replies["2103"])
    }

    func testWithNothingElseToReadEveryReadIsTheLeadBlocks() {
        var pace = CapturePace(polls: [engine], lead: engine)!
        let started = Date(timeIntervalSince1970: 1_000)
        for read in 0..<5 {
            XCTAssertEqual(pace.wanted, engine)
            XCTAssertNotNil(pace.take([0x01], asked: started.addingTimeInterval(Double(read)), captureStarted: started))
        }
    }

    func testAKindWithNoBlocksGivesItsReadsToTheOthers() {
        // No quick and no steady blocks: the rest take every other read in turn.
        var pace = CapturePace(polls: [engine, fluid, cam], lead: engine)!
        var none = run(&pace, reads: 3)
        none = run(&pace, reads: 8)
        XCTAssertEqual(none.asked, [engine, fluid, engine, cam, engine, fluid, engine, cam])
    }

    func testTheGatherIsPacedOnlyWhenTheCaptureReadsTheEngineBlock() throws {
        let rules = try Rules.bundled()
        let all = CaptureGroups.polls(for: CaptureGroups.standard)
        let lead = CaptureGather.lead(for: all, rules: rules)
        XCTAssertEqual(lead, engine)
        XCTAssertTrue(CaptureGather(polls: all, lead: lead, rules: rules).isPaced)

        let knock = CaptureIDs.parse("21:37,21:45").polls
        XCTAssertNil(CaptureGather.lead(for: knock, rules: rules))
        XCTAssertFalse(CaptureGather(polls: knock, lead: nil, rules: rules).isPaced)
        // Asked for evenly: a whole pass to a row, whatever the capture reads.
        XCTAssertFalse(CaptureGather(polls: all, lead: nil, rules: rules).isPaced)
    }

    func testAPacedCaptureSaysSoInItsSidecarAndAWholeOneDoesNot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pace-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }

        let paced = try CaptureWriter(directory: directory, name: "paced", polls: polls, lead: engine,
                                      listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "test")
        XCTAssertEqual(try CaptureMeta(data: Data(contentsOf: paced.sidecarURL)).pace, "2101")

        let whole = try CaptureWriter(directory: directory, name: "whole", polls: polls,
                                      listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "test")
        let text = try String(contentsOf: whole.sidecarURL, encoding: .utf8)
        XCTAssertNil(try CaptureMeta(data: Data(contentsOf: whole.sidecarURL)).pace)
        XCTAssertFalse(text.contains("pace"))

        // A lead block the capture does not read is not a pace.
        let other = try CaptureWriter(directory: directory, name: "other", polls: [trims, gear], lead: engine,
                                      listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "test")
        XCTAssertNil(other.lead)
    }
}
