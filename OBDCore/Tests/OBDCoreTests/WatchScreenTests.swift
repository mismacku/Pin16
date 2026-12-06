import XCTest
@testable import OBDCore

final class WatchScreenTests: XCTestCase {

    private let moment = Date(timeIntervalSince1970: 1_796_500_000)

    private func later(_ seconds: TimeInterval) -> Date {
        moment.addingTimeInterval(seconds)
    }

    private func recording(marks: Int, name: String = "drive-1") -> WatchStatus.Recording {
        WatchStatus.Recording(name: name, started: moment, marks: marks)
    }

    private func recordingRemote(marks: Int, reachable: Bool = true) -> WatchRemote {
        WatchRemote(status: WatchStatus(link: .truck, recording: recording(marks: marks), sent: later(1)), reachable: reachable)
    }

    // MARK: Which status wins

    func testTheLaterStatusWins() {
        var remote = WatchRemote(reachable: true)
        XCTAssertTrue(remote.take(WatchStatus(link: .truck, sent: later(10))))
        XCTAssertFalse(remote.take(WatchStatus(link: .notConnected, sent: later(5))), "older")
        XCTAssertFalse(remote.take(WatchStatus(link: .notConnected, sent: later(10))), "same time")
        XCTAssertEqual(remote.status?.link, .truck)
        XCTAssertTrue(remote.take(WatchStatus(link: .demo, sent: later(11))))
        XCTAssertEqual(remote.status?.link, .demo)
    }

    func testAProblemIsShownEvenFromAnOlderReply() {
        var remote = WatchRemote(status: WatchStatus(link: .truck, sent: later(10)), reachable: true)
        remote.answer(WatchStatus(link: .truck, problem: "Nothing is being recorded.", sent: later(5)))
        XCTAssertEqual(remote.notice, "Nothing is being recorded.")
        XCTAssertEqual(remote.status?.sent, later(10))
        remote.clearNotice()
        XCTAssertNil(remote.notice)
    }

    func testAReplyWithoutAProblemLeavesNoNotice() {
        var remote = WatchRemote(reachable: true)
        remote.answer(WatchStatus(link: .truck, sent: later(1)))
        XCTAssertNil(remote.notice)
    }

    // MARK: The screen

    func testBeforeTheFirstStatus() {
        XCTAssertEqual(WatchRemote(reachable: true).screen, .message("Asking the phone…"))
        guard case .message = WatchRemote(reachable: false).screen else {
            return XCTFail("out of reach is a line, not a button")
        }
    }

    func testConnectedAndNotRecordingOffersRecord() {
        XCTAssertEqual(WatchRemote(status: WatchStatus(link: .truck, sent: moment), reachable: true).screen, .ready)
        XCTAssertEqual(WatchRemote(status: WatchStatus(link: .demo, sent: moment), reachable: true).screen, .ready)
    }

    func testNothingToDoFromTheWristIsALine() {
        let cases: [WatchRemote] = [
            WatchRemote(status: WatchStatus(link: .notConnected, sent: moment), reachable: true),
            WatchRemote(status: WatchStatus(link: .replay, sent: moment), reachable: true),
            WatchRemote(status: WatchStatus(link: .truck, sent: moment), reachable: false),
        ]
        for remote in cases {
            guard case .message(let text) = remote.screen else {
                return XCTFail("\(remote.screen) offers a button")
            }
            XCTAssertFalse(text.isEmpty)
        }
        XCTAssertEqual(
            WatchRemote(status: WatchStatus(link: .notConnected, sent: moment), reachable: true).screen,
            .message("Open Pin16 on the phone and connect.")
        )
    }

    func testARecordingShowsMarkAndStop() {
        XCTAssertEqual(recordingRemote(marks: 2).screen, .recording(started: moment, marks: 2, waiting: 0, canStop: true))
    }

    /// Out of reach, the drive is probably still going: Mark stays, and Stop, which
    /// cannot wait for the phone, goes.
    func testOutOfReachARecordingKeepsMarkButNotStop() {
        var remote = recordingRemote(marks: 2, reachable: false)
        remote.tapMark()
        XCTAssertEqual(remote.screen, .recording(started: moment, marks: 3, waiting: 1, canStop: false))
    }

    // MARK: Marks

    func testATapCountsAtOnce() {
        var remote = recordingRemote(marks: 2)
        remote.tapMark()
        remote.tapMark()
        XCTAssertEqual(remote.marks, 4)
        XCTAssertEqual(remote.waiting, 2)
    }

    func testThePhoneCountingTheTapsDoesNotCountThemTwice() {
        var remote = recordingRemote(marks: 2)
        remote.tapMark()
        remote.tapMark()
        // A pushed status counts the first tap, before its reply arrives.
        remote.take(WatchStatus(link: .truck, recording: recording(marks: 3), sent: later(2)))
        XCTAssertEqual(remote.marks, 4)
        XCTAssertEqual(remote.waiting, 1)
        // The replies arrive, the second newer than the push, the first older.
        remote.answerMark(WatchStatus(link: .truck, recording: recording(marks: 4), sent: later(3)))
        remote.answerMark(WatchStatus(link: .truck, recording: recording(marks: 3), sent: later(2)))
        XCTAssertEqual(remote.marks, 4)
        XCTAssertEqual(remote.waiting, 0)
        XCTAssertNil(remote.notice)
    }

    func testMarksMadeOnThePhoneShowAsTheyCome() {
        var remote = recordingRemote(marks: 2)
        remote.tapMark()
        remote.take(WatchStatus(link: .truck, recording: recording(marks: 5), sent: later(2)))
        XCTAssertEqual(remote.marks, 5)
        remote.tapMark()
        XCTAssertEqual(remote.marks, 6)
    }

    func testARefusedMarkIsTakenBack() {
        var remote = recordingRemote(marks: 2)
        remote.tapMark()
        remote.answerMark(WatchStatus(link: .truck, recording: recording(marks: 2), problem: "Not marked.", sent: later(2)))
        XCTAssertEqual(remote.marks, 2)
        XCTAssertEqual(remote.waiting, 0)
        XCTAssertEqual(remote.notice, "Not marked.")
    }

    func testTapsDoNotCarryIntoTheNextRecording() {
        var remote = recordingRemote(marks: 2, reachable: false)
        remote.tapMark()
        remote.reachable = true
        remote.take(WatchStatus(link: .truck, sent: later(2)))
        XCTAssertEqual(remote.screen, .ready)
        let next = WatchStatus.Recording(name: "drive-2", started: later(3), marks: 0)
        remote.take(WatchStatus(link: .truck, recording: next, sent: later(4)))
        XCTAssertEqual(remote.marks, 0)
        XCTAssertEqual(remote.waiting, 0)
    }

    func testATapWithNoRecordingCountsNothing() {
        var remote = WatchRemote(status: WatchStatus(link: .truck, sent: moment), reachable: true)
        remote.tapMark()
        XCTAssertEqual(remote.marks, 0)
        XCTAssertEqual(remote.screen, .ready)
    }

    // MARK: Fixed states

    func testFixedStatesForScreenshots() {
        let started = moment.addingTimeInterval(-102)
        XCTAssertEqual(WatchRemote.fixed(arguments: ["app", "-state", "idle"], now: moment)?.screen, .ready)
        XCTAssertEqual(
            WatchRemote.fixed(arguments: ["app", "-state", "recording"], now: moment)?.screen,
            .recording(started: started, marks: 3, waiting: 0, canStop: true)
        )
        XCTAssertEqual(WatchRemote.fixed(arguments: ["app", "-state", "recording"], now: moment)?.status?.recording?.name, "demo-drive")
        XCTAssertEqual(
            WatchRemote.fixed(arguments: ["app", "-state", "notconnected"], now: moment)?.screen,
            .message("Open Pin16 on the phone and connect.")
        )
        guard case .message = WatchRemote.fixed(arguments: ["app", "-state", "unreachable"], now: moment)?.screen else {
            return XCTFail("unreachable is a line")
        }
        for name in WatchRemote.fixedStateNames {
            XCTAssertNotNil(WatchRemote.fixed(arguments: ["-state", name], now: moment), name)
        }
    }

    func testNoFixedStateWithoutAKnownName() {
        XCTAssertNil(WatchRemote.fixed(arguments: ["app"], now: moment))
        XCTAssertNil(WatchRemote.fixed(arguments: ["app", "-state"], now: moment))
        XCTAssertNil(WatchRemote.fixed(arguments: ["app", "-state", "moon"], now: moment))
    }
}
