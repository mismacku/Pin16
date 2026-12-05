import XCTest
@testable import OBDCore

final class SprintTimerTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A synthetic run the way the truck reports it: replies about fourteen times a
    /// second, the speed refreshed on every other one (about seven a second) and in whole
    /// km/h, rounded down. The truck stands for `standing` seconds, then gains
    /// `acceleration` m/s² up to `topKmh`, then holds it. `phase` shifts the readings
    /// against the moment it moves.
    private struct Run {
        var standing = 2.0
        var acceleration = 4.0
        var topKmh = 250.0
        var phase = 0.0
        var length = 25.0

        func speed(at t: Double) -> Double {
            let moving = max(t - standing, 0)
            return min(acceleration * moving * 3.6, topKmh)
        }

        func readings() -> [(Double, Double)] {
            var out: [(Double, Double)] = []
            var t = phase
            var held = 0.0
            var step = 0
            while t <= length {
                if step % 2 == 0 {
                    held = speed(at: t).rounded(.down)
                }
                out.append((t, held))
                t += 1.0 / 14
                step += 1
            }
            return out
        }
    }

    private func drive(_ timer: inout SprintTimer, _ readings: [(Double, Double)]) -> [SprintResult] {
        var results: [SprintResult] = []
        for (t, kmh) in readings {
            if let result = timer.add(speedKmh: kmh, at: start.addingTimeInterval(t)) {
                results.append(result)
            }
        }
        return results
    }

    func testAFullThrottleRunIsTimedToWithinAboutASixthOfASecond() throws {
        // At 4 m/s²: 0-60 in 6.706 s; the eighth mile in 10.03 s at 89.8 mph; the
        // quarter in 14.18 s at 126.9 mph.
        for phase in stride(from: 0.0, to: 0.14, by: 0.02) {
            var timer = SprintTimer()
            let results = drive(&timer, Run(phase: phase).readings())
            XCTAssertEqual(results.count, 1, "phase \(phase)")
            let run = try XCTUnwrap(results.first)
            XCTAssertEqual(try XCTUnwrap(run.zeroToSixty), 6.706, accuracy: 0.15, "phase \(phase)")
            let eighth = try XCTUnwrap(run.eighthMile)
            XCTAssertEqual(eighth.seconds, 10.030, accuracy: 0.15, "phase \(phase)")
            XCTAssertEqual(eighth.trapMPH, 89.76, accuracy: 1.5, "phase \(phase)")
            let quarter = try XCTUnwrap(run.quarterMile)
            XCTAssertEqual(quarter.seconds, 14.184, accuracy: 0.15, "phase \(phase)")
            XCTAssertEqual(quarter.trapMPH, 126.94, accuracy: 1.5, "phase \(phase)")
            XCTAssertEqual(timer.phase, .waitingForStop)
        }
    }

    func testItArmsOnlyAfterStandingStillForASecond() {
        var timer = SprintTimer()
        _ = timer.add(speedKmh: 0, at: start)
        _ = timer.add(speedKmh: 0, at: start.addingTimeInterval(0.5))
        XCTAssertEqual(timer.phase, .waitingForStop)
        _ = timer.add(speedKmh: 0, at: start.addingTimeInterval(1.0))
        XCTAssertEqual(timer.phase, .ready)
        _ = timer.add(speedKmh: 2, at: start.addingTimeInterval(1.1))
        XCTAssertEqual(timer.phase, .running(started: start.addingTimeInterval(1.0)))
        XCTAssertNotNil(timer.current)

        // Standing for half a second is not enough: rolling away is not a run.
        var brief = SprintTimer()
        let results = drive(&brief, Run(standing: 0.5, length: 20).readings())
        XCTAssertTrue(results.isEmpty)
    }

    func testLiftingAbandonsTheRunButKeepsWhatItReached() throws {
        // Up to 110 km/h, past 60 mph, then off the throttle before the eighth mile.
        var readings = Run(topKmh: 110, length: 9).readings()
        let last = readings[readings.count - 1].0
        for i in 1...20 {
            readings.append((last + Double(i) / 14, 110 - Double(i)))
        }
        var timer = SprintTimer()
        let results = drive(&timer, readings)
        let run = try XCTUnwrap(results.first)
        XCTAssertEqual(results.count, 1)
        XCTAssertNotNil(run.zeroToSixty)
        XCTAssertNil(run.eighthMile)
        XCTAssertNil(run.quarterMile)
        XCTAssertEqual(timer.phase, .waitingForStop)
    }

    func testARunThatReachesNoMarkHandsNothingBack() {
        // Pull away to 30 km/h and stop again.
        var readings: [(Double, Double)] = []
        for i in 0...20 { readings.append((Double(i) / 10, 0)) }
        for i in 1...30 { readings.append((2 + Double(i) / 10, Double(i))) }
        for i in 1...30 { readings.append((5 + Double(i) / 10, Double(30 - i))) }
        var timer = SprintTimer()
        XCTAssertTrue(drive(&timer, readings).isEmpty)
        XCTAssertNil(timer.current)
    }

    func testALinkDropAbandonsTheRun() {
        var timer = SprintTimer()
        let readings = Run(length: 4).readings()
        _ = drive(&timer, readings)
        guard case .running = timer.phase else {
            return XCTFail("should be running")
        }
        _ = timer.add(speedKmh: 120, at: start.addingTimeInterval(10))
        XCTAssertEqual(timer.phase, .waitingForStop)
        XCTAssertNil(timer.current)
    }

    func testRecordsKeepTheLastAndTheBestOfEach() throws {
        var records = SprintRecords()
        let quick = SprintResult(started: start, zeroToSixty: 6.5,
                                 eighthMile: .init(seconds: 10.2, trapMPH: 88),
                                 quarterMile: .init(seconds: 14.5, trapMPH: 120))
        let slow = SprintResult(started: start.addingTimeInterval(600), zeroToSixty: 7.4,
                                eighthMile: .init(seconds: 9.9, trapMPH: 90))
        records.add(quick)
        records.add(slow)
        XCTAssertEqual(records.last, slow)
        XCTAssertEqual(records.bestZeroToSixty, 6.5)
        XCTAssertEqual(records.bestEighthMile, .init(seconds: 9.9, trapMPH: 90))
        XCTAssertEqual(records.bestQuarterMile, .init(seconds: 14.5, trapMPH: 120))

        // A replayed run is shown but sets no best.
        let replayed = SprintResult(started: start, zeroToSixty: 5)
        records.show(replayed)
        XCTAssertEqual(records.last, replayed)
        XCTAssertEqual(records.bestZeroToSixty, 6.5)

        let restored = try JSONDecoder().decode(SprintRecords.self, from: JSONEncoder().encode(records))
        XCTAssertEqual(restored, records)

        records.resetBests()
        XCTAssertNil(records.bestZeroToSixty)
        XCTAssertNil(records.bestQuarterMile)
        XCTAssertEqual(records.last, replayed)
    }
}
