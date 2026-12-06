import XCTest
@testable import OBDCore

final class LockScreenPacerTests: XCTestCase {

    private let moment = Date(timeIntervalSince1970: 1_796_500_000)

    private func at(_ seconds: TimeInterval) -> Date {
        moment.addingTimeInterval(seconds)
    }

    private func status(coolant: Double = 90, marks: Int = 0, alarm: String? = nil) -> LockScreenStatus {
        LockScreenStatus(
            readings: [LockScreenReading(field: "coolant", title: "Coolant", value: String(Int(coolant)), unit: "°F", level: .normal)],
            marks: marks,
            alarm: alarm
        )
    }

    func testTheFirstStatusGoesAtOnce() {
        var pacer = LockScreenPacer()
        XCTAssertEqual(pacer.offer(status(), at: at(0)), LockScreenPacer.Update(status: status(), alert: false))
        XCTAssertEqual(pacer.lastSentAt, at(0))
    }

    func testTheFirstStatusAlertsIfAnAlarmIsUp() {
        var pacer = LockScreenPacer()
        XCTAssertEqual(pacer.offer(status(alarm: "Coolant 245 °F"), at: at(0))?.alert, true)
    }

    func testAnUnchangedStatusWaitsForTheRefresh() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(), at: at(0))
        XCTAssertNil(pacer.offer(status(), at: at(1)))
        XCTAssertNil(pacer.offer(status(), at: at(14.9)))
        XCTAssertEqual(pacer.offer(status(), at: at(15)), LockScreenPacer.Update(status: status(), alert: false))
        XCTAssertNil(pacer.offer(status(), at: at(16)))
    }

    func testAChangeGoesAtMostEveryTwoSeconds() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(coolant: 190), at: at(0))
        XCTAssertNil(pacer.offer(status(coolant: 191), at: at(0.5)))
        XCTAssertNil(pacer.offer(status(coolant: 192), at: at(1.99)))
        XCTAssertEqual(pacer.offer(status(coolant: 192), at: at(2))?.status, status(coolant: 192))
        XCTAssertNil(pacer.offer(status(coolant: 193), at: at(3)))
        XCTAssertNotNil(pacer.offer(status(coolant: 193), at: at(4.1)))
    }

    func testAChangeBackToWhatWasSentIsNotSent() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(coolant: 190), at: at(0))
        XCTAssertNil(pacer.offer(status(coolant: 191), at: at(1)))
        XCTAssertNil(pacer.offer(status(coolant: 190), at: at(3)))
    }

    func testANewMarkGoesAtOnceWithoutAlerting() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(), at: at(0))
        XCTAssertEqual(pacer.offer(status(marks: 1), at: at(0.2)), LockScreenPacer.Update(status: status(marks: 1), alert: false))
        XCTAssertEqual(pacer.offer(status(marks: 2), at: at(0.3))?.alert, false)
    }

    func testANewAlarmGoesAtOnceAndAlerts() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(), at: at(0))
        let up = pacer.offer(status(alarm: "Transmission fluid 255 °F"), at: at(0.1))
        XCTAssertEqual(up?.alert, true)
        // The same alarm still up is not news.
        XCTAssertNil(pacer.offer(status(alarm: "Transmission fluid 255 °F"), at: at(0.5)))
        // Another alarm is.
        XCTAssertEqual(pacer.offer(status(alarm: "Coolant 245 °F"), at: at(0.6))?.alert, true)
    }

    func testAnAlarmGoingDownGoesAtOnceWithoutAlerting() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(alarm: "Coolant 245 °F"), at: at(0))
        XCTAssertEqual(pacer.offer(status(), at: at(0.1)), LockScreenPacer.Update(status: status(), alert: false))
        // And the same alarm coming back alerts again.
        XCTAssertEqual(pacer.offer(status(alarm: "Coolant 245 °F"), at: at(0.2))?.alert, true)
    }

    func testAClockSetBackDoesNotHoldUpdates() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(coolant: 190), at: at(100))
        XCTAssertNotNil(pacer.offer(status(coolant: 191), at: at(50)))
    }

    func testResetStartsOver() {
        var pacer = LockScreenPacer()
        _ = pacer.offer(status(), at: at(0))
        pacer.reset()
        XCTAssertNil(pacer.lastSent)
        XCTAssertNotNil(pacer.offer(status(), at: at(0.1)))
    }

    func testIntervalsCanBeSet() {
        var pacer = LockScreenPacer(minimumInterval: 5, refreshInterval: 10)
        _ = pacer.offer(status(coolant: 190), at: at(0))
        XCTAssertNil(pacer.offer(status(coolant: 191), at: at(4)))
        XCTAssertNotNil(pacer.offer(status(coolant: 191), at: at(5)))
    }
}
