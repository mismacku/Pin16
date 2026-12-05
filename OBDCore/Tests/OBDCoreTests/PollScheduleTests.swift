import XCTest
@testable import OBDCore

final class PollScheduleTests: XCTestCase {

    private func polls(_ keys: String...) -> [Poll] {
        keys.compactMap { Poll(key: $0) }
    }

    func testTheFirstPassReadsEverythingThenFastPlusOneSlowInTurn() {
        let all = polls("2101", "2103", "2104", "2125", "2185", "0133")
        var schedule = PollSchedule(polls: all, fast: Set(polls("2101", "2125", "2185")))

        XCTAssertEqual(schedule.fast.map(\.key), ["2101", "2125", "2185"])
        XCTAssertEqual(schedule.slow.map(\.key), ["2103", "2104", "0133"])

        // Everything once, fast blocks first.
        XCTAssertEqual(schedule.next().map(\.key), ["2101", "2125", "2185", "2103", "2104", "0133"])
        // Then the fast blocks every pass and the slow ones one at a time, round and round.
        XCTAssertEqual(schedule.next().map(\.key), ["2101", "2125", "2185", "2103"])
        XCTAssertEqual(schedule.next().map(\.key), ["2101", "2125", "2185", "2104"])
        XCTAssertEqual(schedule.next().map(\.key), ["2101", "2125", "2185", "0133"])
        XCTAssertEqual(schedule.next().map(\.key), ["2101", "2125", "2185", "2103"])
    }

    func testEverySlowBlockComesRoundWithinOneCycle() {
        let all = polls("2101", "2103", "2104", "2105", "2151", "2182", "21AD", "0133")
        var schedule = PollSchedule(polls: all, fast: Set(polls("2101")))
        _ = schedule.next()

        var seen = Set<String>()
        for _ in 0..<schedule.slow.count {
            let pass = schedule.next()
            XCTAssertEqual(pass.count, 2)
            XCTAssertEqual(pass.first?.key, "2101")
            seen.insert(pass[1].key)
        }
        XCTAssertEqual(seen, Set(schedule.slow.map(\.key)))
    }

    func testWithNoFastOrNoSlowBlocksEveryPassReadsEverything() {
        let all = polls("2101", "2103", "2104")

        var none = PollSchedule(polls: all, fast: [])
        XCTAssertEqual(none.next(), all)
        XCTAssertEqual(none.next(), all)

        var every = PollSchedule(polls: all, fast: Set(all))
        XCTAssertEqual(every.next(), all)
        XCTAssertEqual(every.next(), all)
    }

    func testTheBundledRulesGiveThreeFastBlocks() throws {
        let rules = try Rules.bundled().addingStandardFields()
        let driving: Set<String> = [
            "rpm", "load", "throttle", "maf", "speed", "gear_bits", "gear_commanded", "lockup",
        ]
        let fast = rules.polls(for: driving)
        XCTAssertEqual(Set(fast.map(\.key)), ["2101", "2125", "2185"])

        var schedule = PollSchedule(polls: rules.polls, fast: fast)
        XCTAssertEqual(schedule.next().count, rules.polls.count)
        XCTAssertEqual(schedule.next().count, 4)
        XCTAssertEqual(schedule.slow.count, rules.polls.count - 3)

        // A name the rules do not have asks for nothing.
        XCTAssertEqual(rules.polls(for: ["no_such_field"]), [])
    }

    func testEveryScheduledRequestIsStillOnTheReadOnlyList() throws {
        let rules = try Rules.bundled().addingStandardFields()
        var schedule = PollSchedule(polls: rules.polls, fast: rules.polls(for: ["rpm"]))
        for _ in 0..<20 {
            for poll in schedule.next() {
                XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request))
            }
        }
    }
}
