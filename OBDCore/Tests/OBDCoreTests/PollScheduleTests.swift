import XCTest
@testable import OBDCore

final class PollScheduleTests: XCTestCase {

    private func polls(_ keys: String...) -> [Poll] {
        keys.compactMap { Poll(key: $0) }
    }

    /// The first call's blocks, then the next `count` reads by key.
    private func run(_ schedule: inout PollSchedule, _ count: Int) -> [String] {
        (0..<count).flatMap { _ in schedule.next().map(\.key) }
    }

    func testTheFirstCallReadsEverythingThenOneAtATime() {
        let all = polls("2101", "2103", "2125", "0133")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(all))
        XCTAssertEqual(schedule.next(), all)
        for _ in 0..<20 {
            XCTAssertEqual(schedule.next().count, 1)
        }
    }

    /// The built-in Dash: engine, gear and lock-up on screen, everything else not.
    func testTheEngineBlockTakesEveryOtherReadAndTheOthersTakeTurns() {
        let all = polls("2101", "2103", "2104", "2125", "2185", "0133")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(polls("2101", "2125", "2185")))
        _ = schedule.next()

        XCTAssertEqual(run(&schedule, 18), [
            "2101", "2125", "2101", "2185", "2101", "2103",
            "2101", "2125", "2101", "2185", "2101", "2104",
            "2101", "2125", "2101", "2185", "2101", "0133",
        ])
    }

    func testEveryUnwatchedBlockStillComesRound() {
        let all = polls("2101", "2103", "2104", "2105", "2151", "2125", "2185", "2182", "21AD", "0133")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(polls("2101", "2125", "2185")))
        _ = schedule.next()

        // Seven unwatched blocks, one in every six reads.
        let reads = run(&schedule, 42)
        XCTAssertEqual(reads.filter { $0 == "2101" }.count, 21)
        XCTAssertEqual(reads.filter { $0 == "2125" }.count, 7)
        XCTAssertEqual(reads.filter { $0 == "2185" }.count, 7)
        for key in ["2103", "2104", "2105", "2151", "2182", "21AD", "0133"] {
            XCTAssertEqual(reads.filter { $0 == key }.count, 1, key)
        }
    }

    /// The Data tab: everything on screen.
    func testWithEverythingWatchedTheEngineStillTakesEveryOtherRead() {
        let all = polls("2101", "2103", "2125", "0133")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(all))
        _ = schedule.next()
        XCTAssertEqual(run(&schedule, 8), ["2101", "2103", "2101", "2125", "2101", "0133", "2101", "2103"])
    }

    /// A page of nothing but engine values.
    func testWithOnlyTheEngineWatchedItTakesThreeReadsInFour() {
        let all = polls("2101", "2103", "2125")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(polls("2101")))
        _ = schedule.next()
        XCTAssertEqual(run(&schedule, 8), ["2101", "2101", "2101", "2103", "2101", "2101", "2101", "2125"])

        var alone = PollSchedule(polls: polls("2101"), engine: all[0], watched: Set(polls("2101")))
        _ = alone.next()
        XCTAssertEqual(run(&alone, 3), ["2101", "2101", "2101"])
    }

    /// A page with no engine values: the engine block waits with the unwatched ones.
    func testWithTheEngineOffScreenTheWatchedBlocksShareTheReads() {
        let all = polls("2101", "2103", "2125", "2185")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(polls("2125", "2185")))
        _ = schedule.next()
        XCTAssertEqual(run(&schedule, 6), ["2125", "2185", "2101", "2125", "2185", "2103"])
    }

    func testWithNothingWatchedEveryBlockTakesItsTurn() {
        let all = polls("2101", "2103", "2125")
        var schedule = PollSchedule(polls: all, engine: all[0])
        _ = schedule.next()
        XCTAssertEqual(run(&schedule, 6), ["2101", "2103", "2125", "2101", "2103", "2125"])

        var empty = PollSchedule(polls: [], engine: all[0], watched: Set(all))
        XCTAssertEqual(empty.next(), [])
        XCTAssertEqual(empty.next(), [])
    }

    func testChangingWhatIsWatchedTakesEffectOnTheNextRead() {
        let all = polls("2101", "2103", "2125", "2185", "21AD")
        var schedule = PollSchedule(polls: all, engine: all[0], watched: Set(polls("2101", "2125", "2185")))
        _ = schedule.next()
        XCTAssertEqual(run(&schedule, 4), ["2101", "2125", "2101", "2185"])

        // A page showing cam timing opens.
        schedule.watched = Set(polls("2101", "21AD"))
        XCTAssertEqual(run(&schedule, 6), ["2101", "21AD", "2101", "2103", "2101", "21AD"])

        // An engine block the rules do not have is no engine block.
        let stranger = PollSchedule(polls: all, engine: Poll(key: "21FF"))
        XCTAssertNil(stranger.engine)
    }

    /// While recording, the screen's reads keep the engine block lively.
    func testTheScreensPickWhileRecording() {
        let all = polls("2101", "2103", "2125", "2185", "21AD")
        let dash = Set(polls("2101", "2125", "2185"))

        // The recording reads everything on screen: the screen's reads all go to the engine block.
        var covered = PollSchedule(polls: all, engine: all[0], watched: dash)
        XCTAssertEqual((0..<6).map { _ in covered.screenPick(logged: Set(all))?.key }, Array(repeating: "2101", count: 6))

        // It leaves out gear and lock-up: every fourth of the screen's reads goes to one of them.
        var partial = PollSchedule(polls: all, engine: all[0], watched: dash)
        let logged = Set(polls("2101", "2103"))
        XCTAssertEqual((0..<8).map { _ in partial.screenPick(logged: logged)?.key },
                       ["2101", "2101", "2101", "2125", "2101", "2101", "2101", "2185"])

        // A page with no engine values: only what the recording does not read, or nothing.
        var cams = PollSchedule(polls: all, engine: all[0], watched: Set(polls("21AD", "2103")))
        XCTAssertEqual((0..<3).map { _ in cams.screenPick(logged: logged)?.key }, ["21AD", "21AD", "21AD"])
        XCTAssertNil(cams.screenPick(logged: Set(all)))

        var nothing = PollSchedule(polls: all, engine: all[0])
        XCTAssertNil(nothing.screenPick(logged: []))
    }

    func testTheBundledRules() throws {
        let rules = try Rules.bundled().addingStandardFields()
        let engine = try XCTUnwrap(rules.polls(for: ["rpm"]).first)
        XCTAssertEqual(engine.key, "2101")

        let dash: Set<String> = ["rpm", "load", "throttle", "maf", "speed", "gear_bits", "gear_commanded", "lockup"]
        XCTAssertEqual(Set(rules.polls(for: dash).map(\.key)), ["2101", "2125", "2185"])
        // A name the rules do not have, or a value worked out on the phone, asks for nothing.
        XCTAssertEqual(rules.polls(for: ["no_such_field", "boost"]), [])

        // The link reads the live blocks: the ones only a recording asks for are left out.
        var schedule = PollSchedule(polls: rules.livePolls, engine: engine, watched: rules.polls(for: dash))
        XCTAssertEqual(schedule.next().count, rules.livePolls.count)
        // The engine block takes every other read; the eleven blocks off the screen get
        // one read a round, so 90 reads reach every one.
        let reads = run(&schedule, 90)
        XCTAssertEqual(reads.filter { $0 == "2101" }.count, 45)
        XCTAssertEqual(Set(reads), Set(rules.livePolls.map(\.key)))
    }

    func testEveryScheduledRequestIsStillOnTheReadOnlyList() throws {
        let rules = try Rules.bundled().addingStandardFields()
        var schedule = PollSchedule(polls: rules.polls, engine: rules.polls(for: ["rpm"]).first,
                                    watched: rules.polls(for: ["rpm", "lockup"]))
        for _ in 0..<60 {
            for poll in schedule.next() {
                XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request))
            }
        }
    }

    func testTheRateMeterAveragesTheGapsBetweenMarks() {
        var meter = RateMeter()
        let start = Date(timeIntervalSince1970: 1_000)
        meter.mark(at: start)
        XCTAssertEqual(meter.perSecond, 0)
        meter.mark(at: start.addingTimeInterval(0.1))
        XCTAssertEqual(meter.perSecond, 10, accuracy: 0.001)
        // One slow gap moves the average a fifth of the way.
        meter.mark(at: start.addingTimeInterval(0.3))
        XCTAssertEqual(meter.perSecond, 9, accuracy: 0.001)
        // A mark with no time passed changes nothing.
        meter.mark(at: start.addingTimeInterval(0.3))
        XCTAssertEqual(meter.perSecond, 9, accuracy: 0.001)
    }

    func testALogLineCarriesMilliseconds() {
        // 2026-12-05 17:14:13.482 UTC
        let midnight = 1_796_428_800.0
        let date = Date(timeIntervalSince1970: midnight + 17 * 3600 + 14 * 60 + 13.482)
        XCTAssertEqual(ELM327Session.LogEntry.clock(date), "17:14:13.482Z")
        XCTAssertEqual(ELM327Session.LogEntry.clock(Date(timeIntervalSince1970: midnight)), "00:00:00.000Z")

        let entry = ELM327Session.LogEntry(direction: .tx, text: "2101")
        XCTAssertTrue(entry.line.hasSuffix("Z TX 2101"), entry.line)
        XCTAssertEqual(entry.line.count, "00:00:00.000Z TX 2101".count)
    }
}
