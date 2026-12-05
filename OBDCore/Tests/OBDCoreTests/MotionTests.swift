import XCTest
@testable import OBDCore

final class MotionTests: XCTestCase {

    private let accuracy = 1e-9

    private func assertVector(_ v: Vector3, _ x: Double, _ y: Double, _ z: Double,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.x, x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(v.y, y, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(v.z, z, accuracy: 1e-9, file: file, line: line)
    }

    /// Gravity for a phone upright in portrait, then tilted back (top away from the
    /// driver) by `degrees`.
    private func tiltedBack(_ degrees: Double) -> Vector3 {
        let r = degrees * .pi / 180
        return Vector3(0, -cos(r), sin(r))
    }

    /// The push Core Motion reports for a truck accelerating `forward` g and `right` g,
    /// with the phone held in `frame`.
    private func felt(forward: Double, right: Double, frame: MotionFrame) -> Vector3 {
        (frame.forward * forward + frame.right * right) * MotionMath.feltSign
    }

    func testUprightPhoneLooksForwardThroughItsBack() {
        let frame = MotionFrame(gravity: Vector3(0, -1, 0))!
        assertVector(frame.down, 0, -1, 0)
        assertVector(frame.forward, 0, 0, -1)
        // The driver faces the screen and the road alike: the screen's right is theirs.
        assertVector(frame.right, 1, 0, 0)
        XCTAssertEqual(frame, MotionFrame.upright)
    }

    func testTiltedBackPhoneStillLooksLevel() {
        let frame = MotionFrame(gravity: tiltedBack(20))!
        XCTAssertEqual(frame.forward.dot(frame.down), 0, accuracy: accuracy)
        XCTAssertEqual(frame.forward.length, 1, accuracy: accuracy)
        XCTAssertEqual(frame.right.length, 1, accuracy: accuracy)
        XCTAssertEqual(frame.right.dot(frame.forward), 0, accuracy: accuracy)
        // Forward lies in the phone's y-z plane, pointing out of the back.
        XCTAssertEqual(frame.forward.x, 0, accuracy: accuracy)
        XCTAssertLessThan(frame.forward.z, 0)
        assertVector(frame.right, 1, 0, 0)
    }

    func testLandscapePhoneKeepsTheDriversRight() {
        // Landscape, turned a quarter clockwise as the driver sees it: the phone's right
        // edge is down (gravity along +x) and its top points to the driver's right.
        let frame = MotionFrame(gravity: Vector3(1, 0, 0))!
        assertVector(frame.forward, 0, 0, -1)
        assertVector(frame.right, 0, 1, 0)
    }

    func testFlatPhoneTakesItsTopAsForward() {
        let frame = MotionFrame(gravity: Vector3(0, 0, -1))!
        assertVector(frame.forward, 0, 1, 0)
        assertVector(frame.right, 1, 0, 0)
    }

    func testNoGravityHasNoFrame() {
        XCTAssertNil(MotionFrame(gravity: .zero))
    }

    func testAcceleratingBrakingAndTurningSigns() {
        for gravity in [Vector3(0, -1, 0), tiltedBack(20), Vector3(1, 0, 0), Vector3(-0.3, -0.9, 0.3)] {
            let frame = MotionFrame(gravity: gravity)!
            let still = gravity.normalized!

            let go = MotionMath.reading(gravity: still, userAcceleration: felt(forward: 0.3, right: 0, frame: frame), frame: frame)
            XCTAssertEqual(go.gLong, 0.3, accuracy: accuracy)
            XCTAssertEqual(go.gLat, 0, accuracy: accuracy)

            let stop = MotionMath.reading(gravity: still, userAcceleration: felt(forward: -0.6, right: 0, frame: frame), frame: frame)
            XCTAssertEqual(stop.gLong, -0.6, accuracy: accuracy)

            let rightTurn = MotionMath.reading(gravity: still, userAcceleration: felt(forward: 0, right: 0.4, frame: frame), frame: frame)
            XCTAssertEqual(rightTurn.gLat, 0.4, accuracy: accuracy)
            XCTAssertEqual(rightTurn.gLong, 0, accuracy: accuracy)

            XCTAssertEqual(go.pitch, 0, accuracy: 1e-6)
            XCTAssertEqual(go.roll, 0, accuracy: 1e-6)
        }
    }

    func testUprightPhoneBrakingReadsFromItsOwnAxes() {
        // Braking, the truck slows: its acceleration points back, towards the driver,
        // which is the phone's +z. Core Motion reports the push the phone feels, -z.
        let frame = MotionFrame.upright
        let reading = MotionMath.reading(gravity: Vector3(0, -1, 0), userAcceleration: Vector3(0, 0, -0.5), frame: frame)
        XCTAssertEqual(reading.gLong, -0.5, accuracy: accuracy)
        // Turning right, the truck accelerates to its right, the phone's +x.
        let turn = MotionMath.reading(gravity: Vector3(0, -1, 0), userAcceleration: Vector3(-0.2, 0, 0), frame: frame)
        XCTAssertEqual(turn.gLat, 0.2, accuracy: accuracy)
    }

    func testNoseUpIsPositivePitch() {
        // Zeroed upright; the truck noses up 10 degrees, so the phone tips back with it.
        let frame = MotionFrame.upright
        let reading = MotionMath.reading(gravity: tiltedBack(10), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(reading.pitch, 10, accuracy: 1e-9)
        XCTAssertEqual(reading.roll, 0, accuracy: 1e-9)

        let down = MotionMath.reading(gravity: tiltedBack(-7), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(down.pitch, -7, accuracy: 1e-9)
    }

    func testPitchCountsFromTheZeroNotFromUpright() {
        let frame = MotionFrame(gravity: tiltedBack(20))!
        let level = MotionMath.reading(gravity: tiltedBack(20), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(level.pitch, 0, accuracy: 1e-9)
        let climbing = MotionMath.reading(gravity: tiltedBack(32), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(climbing.pitch, 12, accuracy: 1e-9)
    }

    func testRightSideDownIsPositiveRoll() {
        // Right side down: gravity tips towards the truck's (and the screen's) right.
        let frame = MotionFrame.upright
        let r = 15.0 * .pi / 180
        let reading = MotionMath.reading(gravity: Vector3(sin(r), -cos(r), 0), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(reading.roll, 15, accuracy: 1e-9)
        XCTAssertEqual(reading.pitch, 0, accuracy: 1e-9)
    }

    func testRollInARotatedCradle() {
        // Zeroed in landscape, gravity along +x; right is the phone's +y.
        let frame = MotionFrame(gravity: Vector3(1, 0, 0))!
        let r = 8.0 * .pi / 180
        let reading = MotionMath.reading(gravity: Vector3(cos(r), sin(r), 0), userAcceleration: .zero, frame: frame)
        XCTAssertEqual(reading.roll, 8, accuracy: 1e-9)
    }

    func testGravityLengthDoesNotChangeTheAngles() {
        let frame = MotionFrame.upright
        let reading = MotionMath.reading(gravity: tiltedBack(10) * 0.97, userAcceleration: .zero, frame: frame)
        XCTAssertEqual(reading.pitch, 10, accuracy: 1e-9)
    }

    func testSmootherFollowsItsTimeConstant() {
        var smoother = Smoother(timeConstant: 0.5)
        XCTAssertEqual(smoother.add(0, elapsed: 0), 0)
        // One time constant after a step: 63% of the way.
        XCTAssertEqual(smoother.add(1, elapsed: 0.5), 1 - exp(-1), accuracy: 1e-12)
        // In small steps it comes to the same.
        var stepped = Smoother(timeConstant: 0.5)
        _ = stepped.add(0, elapsed: 0)
        var last = 0.0
        for _ in 0..<10 {
            last = stepped.add(1, elapsed: 0.05)
        }
        XCTAssertEqual(last, 1 - exp(-1), accuracy: 1e-12)
        smoother.reset()
        XCTAssertNil(smoother.value)
        XCTAssertEqual(smoother.add(5, elapsed: 1), 5)
    }

    func testMotionSmootherUsesItsOwnConstantsForEachPart() {
        var smoother = MotionSmoother()
        _ = smoother.add(MotionReading(gLong: 0, gLat: 0, pitch: 0, roll: 0), elapsed: 0)
        let next = smoother.add(MotionReading(gLong: 1, gLat: -1, pitch: 10, roll: -10), elapsed: 0.25)
        XCTAssertEqual(next.gLong, 1 - exp(-1), accuracy: 1e-12)
        XCTAssertEqual(next.gLat, -(1 - exp(-1)), accuracy: 1e-12)
        XCTAssertEqual(next.pitch, 10 * (1 - exp(-0.5)), accuracy: 1e-12)
        XCTAssertEqual(next.roll, -10 * (1 - exp(-0.5)), accuracy: 1e-12)
    }

    func testPeaksHoldTheLargestEachWayUntilReset() {
        var peaks = GPeaks()
        XCTAssertTrue(peaks.add(gLong: 0.3, gLat: -0.2))
        XCTAssertTrue(peaks.add(gLong: -0.7, gLat: 0.5))
        XCTAssertFalse(peaks.add(gLong: 0.1, gLat: 0.1))
        XCTAssertEqual(peaks.accelerating, 0.3)
        XCTAssertEqual(peaks.braking, 0.7)
        XCTAssertEqual(peaks.left, 0.2)
        XCTAssertEqual(peaks.right, 0.5)
        peaks.reset()
        XCTAssertEqual(peaks, GPeaks())
    }

    func testTraceKeepsOnlyItsSpan() {
        var trace = GTrace(span: 3)
        for step in 0...50 {
            trace.add(gLong: Double(step), gLat: 0, time: Double(step) * 0.1)
        }
        XCTAssertEqual(trace.points.first?.time ?? 0, 2.0, accuracy: 1e-9)
        XCTAssertEqual(trace.points.last?.gLong, 50)
        trace.clear()
        XCTAssertTrue(trace.points.isEmpty)
    }

    func testRateGateHalvesTwentyASecondToTen() {
        var gate = RateGate(interval: 0.1)
        var passed = 0
        for step in 0..<200 {
            // 20 a second, with a little jitter either way.
            let jitter = step % 3 == 0 ? 0.004 : -0.003
            if gate.admit(Double(step) * 0.05 + jitter) {
                passed += 1
            }
        }
        XCTAssertEqual(passed, 100)
    }

    func testRateGateStartsAgainAfterAGap() {
        var gate = RateGate(interval: 0.2)
        XCTAssertTrue(gate.admit(0))
        XCTAssertFalse(gate.admit(0.1))
        XCTAssertTrue(gate.admit(5))
        XCTAssertFalse(gate.admit(5.1))
        XCTAssertTrue(gate.admit(5.2))
    }
}
