import XCTest
@testable import OBDCore

final class WatchLinkTests: XCTestCase {

    private let moment = Date(timeIntervalSince1970: 1_796_500_123.5)

    func testCommandsSurviveTheTrip() {
        let commands: [WatchCommand] = [.status, .startRecording, .stopRecording, .mark(at: moment)]
        for command in commands {
            XCTAssertEqual(WatchCommand(message: command.message), command)
        }
    }

    func testWhatIsNotACommandIsRefused() {
        XCTAssertNil(WatchCommand(message: [:]))
        XCTAssertNil(WatchCommand(message: ["command": "clear"]))
        XCTAssertNil(WatchCommand(message: ["command": 4]))
        XCTAssertNil(WatchCommand(message: ["command": "mark"]), "a mark needs its time")
        XCTAssertNil(WatchCommand(message: ["command": "mark", "at": "now"]))
    }

    /// The watch can ask for three things, and none of them reaches the truck: there is
    /// no command for the adapter, for reading or for clearing codes.
    func testTheWatchCanOnlyAskForARecordingAndAMark() {
        let known = ["status", "start", "stop", "mark"]
        for word in ["clear", "clearCodes", "04", "connect", "disconnect", "read", "request", "send"] {
            XCTAssertFalse(known.contains(word))
            XCTAssertNil(WatchCommand(message: ["command": word, "at": moment]))
        }
    }

    func testAStatusSurvivesTheTrip() {
        let recording = WatchStatus.Recording(name: "cold-start-1", started: moment, marks: 3)
        let statuses = [
            WatchStatus(link: .notConnected, sent: moment),
            WatchStatus(link: .truck, recording: recording, sent: moment),
            WatchStatus(link: .demo, problem: "Nothing is being recorded.", sent: moment),
            WatchStatus(link: .replay, sent: moment),
        ]
        for status in statuses {
            XCTAssertEqual(WatchStatus(message: status.message), status)
        }
    }

    func testAStatusHoldsOnlyPlainValues() {
        let status = WatchStatus(
            link: .truck,
            recording: WatchStatus.Recording(name: "drive-1340", started: moment, marks: 1),
            problem: "x",
            sent: moment
        )
        for (key, value) in status.message {
            XCTAssertTrue(value is String || value is Date || value is Int, "\(key) is not a plain value")
        }
        for (key, value) in WatchCommand.mark(at: moment).message {
            XCTAssertTrue(value is String || value is Date, "\(key) is not a plain value")
        }
    }

    func testWhatIsNotAStatusIsRefused() {
        XCTAssertNil(WatchStatus(message: [:]))
        XCTAssertNil(WatchStatus(message: ["link": "truck"]), "a status says when it was written")
        XCTAssertNil(WatchStatus(message: ["link": "moon", "sent": moment]))
        // A recording needs its name and its start; without both there is none.
        let half = WatchStatus(message: ["link": "truck", "sent": moment, "recordingName": "x"])
        XCTAssertNil(half?.recording)
    }

    func testWhenARecordingCanBeStarted() {
        let recording = WatchStatus.Recording(name: "x", started: moment, marks: 0)
        XCTAssertTrue(WatchStatus(link: .truck).canStartRecording)
        XCTAssertTrue(WatchStatus(link: .demo).canStartRecording)
        XCTAssertFalse(WatchStatus(link: .truck, recording: recording).canStartRecording)
        XCTAssertFalse(WatchStatus(link: .notConnected).canStartRecording)
        XCTAssertFalse(WatchStatus(link: .replay).canStartRecording)
    }
}
