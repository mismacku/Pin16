import XCTest
@testable import OBDCore

final class WatchDeskTests: XCTestCase {

    private let moment = Date(timeIntervalSince1970: 1_796_500_123.5)
    private var recording: WatchStatus.Recording {
        WatchStatus.Recording(name: "drive-1340", started: moment, marks: 0)
    }

    private func plan(_ command: WatchCommand, _ link: WatchStatus.Link, recording: WatchStatus.Recording? = nil,
                      blocks: Int = 3) -> WatchDesk.Plan {
        WatchDesk.plan(for: command, phone: WatchDesk.Phone(link: link, recording: recording), blocksChosen: blocks)
    }

    func testTheLinkIsToldApart() {
        XCTAssertEqual(WatchDesk.link(connected: false, demo: false, replaying: false), .notConnected)
        XCTAssertEqual(WatchDesk.link(connected: false, demo: true, replaying: true), .notConnected,
                       "a replay still connecting is not connected")
        XCTAssertEqual(WatchDesk.link(connected: true, demo: false, replaying: false), .truck)
        XCTAssertEqual(WatchDesk.link(connected: true, demo: true, replaying: false), .demo)
        XCTAssertEqual(WatchDesk.link(connected: true, demo: true, replaying: true), .replay)
    }

    func testAStatusIsOnlyAnswered() {
        for link in [WatchStatus.Link.notConnected, .truck, .demo, .replay] {
            XCTAssertEqual(plan(.status, link), .answer)
        }
        XCTAssertEqual(plan(.status, .truck, recording: recording), .answer)
    }

    func testARecordingStartsOnlyFromTheTruckOrTheDemo() {
        XCTAssertEqual(plan(.startRecording, .truck), .startRecording)
        XCTAssertEqual(plan(.startRecording, .demo), .startRecording)
        XCTAssertEqual(plan(.startRecording, .notConnected), .refuse(WatchDesk.notConnected))
        XCTAssertEqual(plan(.startRecording, .replay), .refuse(WatchDesk.playingBack))
        XCTAssertEqual(plan(.startRecording, .truck, blocks: 0), .refuse(WatchDesk.nothingChosen))
    }

    func testStartingTwiceOnlyAnswers() {
        XCTAssertEqual(plan(.startRecording, .truck, recording: recording), .answer)
    }

    func testStoppingNothingOnlyAnswers() {
        XCTAssertEqual(plan(.stopRecording, .truck, recording: recording), .stopRecording)
        XCTAssertEqual(plan(.stopRecording, .truck), .answer)
        XCTAssertEqual(plan(.stopRecording, .notConnected), .answer)
    }

    func testAMarkNeedsARecordingAndKeepsItsTime() {
        XCTAssertEqual(plan(.mark(at: moment), .truck, recording: recording), .mark(at: moment))
        XCTAssertEqual(plan(.mark(at: moment), .truck), .refuse(WatchDesk.nothingRecorded))
        XCTAssertEqual(plan(.mark(at: moment), .notConnected), .refuse(WatchDesk.nothingRecorded))
    }

    func testWhyAMarkFailed() {
        XCTAssertEqual(WatchDesk.markProblem(stillRecording: false, reason: "disk full"), WatchDesk.nothingRecorded)
        XCTAssertEqual(WatchDesk.markProblem(stillRecording: true, reason: "disk full"), "disk full")
        XCTAssertEqual(WatchDesk.markProblem(stillRecording: true, reason: nil), WatchDesk.markNotSaved)
    }

    /// The watch is told again when the link, the recording or its marks change, which
    /// is when the phone as it sees it is no longer equal.
    func testThePhoneChangesOnlyWithWhatTheWatchShows() {
        let idle = WatchDesk.Phone(link: .truck)
        let recordingPhone = WatchDesk.Phone(link: .truck, recording: recording)
        var marked = recordingPhone
        marked.recording?.marks = 1
        XCTAssertNotEqual(idle, recordingPhone)
        XCTAssertNotEqual(recordingPhone, marked)
        XCTAssertNotEqual(idle, WatchDesk.Phone(link: .demo))
        XCTAssertEqual(recordingPhone, WatchDesk.Phone(link: .truck, recording: recording))
    }

    func testTheStatusCarriesThePhoneAndTheProblem() {
        let phone = WatchDesk.Phone(link: .demo, recording: recording)
        let status = phone.status(problem: WatchDesk.nothingChosen, sent: moment)
        XCTAssertEqual(status, WatchStatus(link: .demo, recording: recording, problem: WatchDesk.nothingChosen, sent: moment))
        XCTAssertNil(phone.status(sent: moment).problem)
        XCTAssertEqual(WatchStatus(message: status.message), status)
    }

    /// Every problem fits a watch face.
    func testTheProblemsAreShort() {
        for text in [WatchDesk.notConnected, WatchDesk.playingBack, WatchDesk.nothingChosen,
                     WatchDesk.nothingRecorded, WatchDesk.markNotSaved] {
            XCTAssertLessThanOrEqual(text.count, 50, text)
        }
    }
}
