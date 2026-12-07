import XCTest
@testable import OBDCore

/// The app tells the schedule which blocks are on screen by the names the screen shows,
/// and the Data tab shows every field, the ones read only for a recording among them. It
/// relies on the schedule picking from its own blocks alone, so that a block it was not
/// given (`StandardFields.recordingOnlyPolls`, with no recording) is never read.
final class LiveStandardScheduleTests: XCTestCase {

    private var rules: Rules!
    private var engine: Poll!
    /// What the Data tab watches: every field's block.
    private var everything: Set<Poll>!

    override func setUpWithError() throws {
        rules = try Rules.bundled().addingStandardFields()
        engine = try XCTUnwrap(rules.polls(for: ["rpm"]).first)
        everything = rules.polls(for: Set(rules.fields.map(\.name)))
        XCTAssertTrue(StandardFields.recordingOnlyPolls.isSubset(of: everything))
    }

    func testTheDataTabNeverReadsARecordingOnlyBlock() {
        var schedule = PollSchedule(polls: rules.livePolls, engine: engine, watched: everything)
        XCTAssertEqual(schedule.next(), rules.livePolls, "the first whole pass")
        var read = Set<Poll>()
        for _ in 0..<300 {
            read.formUnion(schedule.next())
        }
        XCTAssertEqual(read, Set(rules.livePolls))
        XCTAssertTrue(read.isDisjoint(with: StandardFields.recordingOnlyPolls))
    }

    /// Beside a recording that reads a recording-only block, the screen's own picks still
    /// come from the schedule's blocks: the recording's reads are the only ones of it.
    func testTheScreensPicksBesideARecordingLeaveTheRecordingOnlyBlocksOut() {
        let misfireMonitor = rules.polls.filter { $0.service == 0x06 }
        XCTAssertEqual(misfireMonitor.count, 7)
        let logged = Set([engine!] + misfireMonitor)

        var whole = PollSchedule(polls: rules.livePolls, engine: engine, watched: everything)
        var paced = PollSchedule(polls: rules.livePolls, engine: engine, watched: everything)
        var picked = Set<Poll>()
        for _ in 0..<300 {
            if let pick = whole.screenPick(logged: logged) { picked.insert(pick) }
            if let pick = paced.unloggedPick(logged: logged) { picked.insert(pick) }
        }
        XCTAssertFalse(picked.isEmpty)
        XCTAssertTrue(picked.isSubset(of: Set(rules.livePolls)))
        XCTAssertTrue(picked.isDisjoint(with: StandardFields.recordingOnlyPolls))
    }

    /// A recording played back: the live blocks and the recording-only blocks it has, and
    /// none of the others, whatever the screen shows.
    func testAPlaybackReadsTheRecordingOnlyBlocksItWasGivenAndNoOthers() {
        let held = rules.polls.filter { ["06A1", "06A2", "06A3", "06A4", "06A5", "06A6", "06A7", "0106"].contains($0.key) }
        var schedule = PollSchedule(polls: rules.livePolls + held, engine: engine, watched: everything)
        var read = Set(schedule.next())
        for _ in 0..<300 {
            read.formUnion(schedule.next())
        }
        XCTAssertEqual(read, Set(rules.livePolls + held))
        XCTAssertEqual(read.intersection(StandardFields.recordingOnlyPolls), Set(held))
    }
}
