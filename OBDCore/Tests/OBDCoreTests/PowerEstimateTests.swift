import XCTest
@testable import OBDCore

final class PowerEstimateTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testBSFCRisesFromLeanToRich() {
        XCTAssertEqual(PowerEstimate.bsfc(lambda: 1.05), 0.50)
        XCTAssertEqual(PowerEstimate.bsfc(lambda: 0.95), 0.50)
        XCTAssertEqual(PowerEstimate.bsfc(lambda: 0.875), 0.55, accuracy: 1e-12)
        XCTAssertEqual(PowerEstimate.bsfc(lambda: 0.80), 0.60, accuracy: 1e-12)
        XCTAssertEqual(PowerEstimate.bsfc(lambda: 0.70), 0.60)
    }

    func testEnginePowerAndTorqueFromFuel() throws {
        // 1 g/s is 7.937 lb/h; at 0.50 lb/hp-h that is 15.87 hp.
        XCTAssertEqual(PowerEstimate.engineHorsepower(fuelGramsPerSecond: 1, lambda: 1), 15.873, accuracy: 0.001)
        // Rich, the same fuel makes less.
        XCTAssertEqual(PowerEstimate.engineHorsepower(fuelGramsPerSecond: 1, lambda: 0.8), 13.228, accuracy: 0.001)
        XCTAssertEqual(PowerEstimate.engineHorsepower(fuelGramsPerSecond: 0, lambda: 1.99), 0)
        XCTAssertEqual(try XCTUnwrap(PowerEstimate.torque(horsepower: 100, rpm: 5252)), 100, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(PowerEstimate.torque(horsepower: 100, rpm: 2626)), 200, accuracy: 1e-12)
        XCTAssertNil(PowerEstimate.torque(horsepower: 5, rpm: 500))
    }

    func testAirDensityFromTheBarometerAndIntakeAir() {
        XCTAssertEqual(PowerEstimate.airDensity(barometer: 101.325, intakeTemperature: 15), 1.225, accuracy: 0.001)
        // A mile up on a warm day.
        XCTAssertEqual(PowerEstimate.airDensity(barometer: 82, intakeTemperature: 25), 0.958, accuracy: 0.001)
        XCTAssertEqual(PowerEstimate.airDensity(barometer: nil, intakeTemperature: 25), 1.0)
        XCTAssertEqual(PowerEstimate.airDensity(barometer: 82, intakeTemperature: nil), 1.0)
    }

    func testWheelPowerIsForceTimesSpeed() {
        // 2,000 kg at 20 m/s gaining 2 m/s²: 4,000 N to speed up, 220 N of drag at
        // density 1, 235.4 N of rolling, times 20 m/s.
        let hp = PowerEstimate.wheelHorsepower(mass: 2000, speed: 20, acceleration: 2, airDensity: 1)
        XCTAssertEqual(hp, (4000 + 220 + 0.012 * 2000 * 9.80665) * 20 / 745.699872, accuracy: 1e-9)
        XCTAssertEqual(hp, 119.49, accuracy: 0.01)
    }

    /// Readings of a truck gaining `acceleration` m/s² from `fromKmh`, in whole km/h at
    /// seven a second.
    private func feed(_ fit: inout AccelerationFit, fromKmh: Double, acceleration: Double, seconds: Double) {
        var t = 0.0
        while t <= seconds {
            let kmh = (fromKmh + acceleration * 3.6 * t).rounded(.down)
            fit.add(speedKmh: kmh, at: start.addingTimeInterval(t))
            t += 1.0 / 7
        }
    }

    func testTheSlopeOfWholeKmhReadingsIsTheAcceleration() throws {
        var fit = AccelerationFit()
        feed(&fit, fromKmh: 40, acceleration: 3, seconds: 3)
        let now = try XCTUnwrap(fit.current)
        XCTAssertEqual(now.acceleration, 3, accuracy: 0.2)
        XCTAssertEqual(now.speed, (40 + 3 * 3.6 * 3) / 3.6, accuracy: 0.4)
        XCTAssertNotNil(fit.wheelHorsepower(mass: 2132, airDensity: 1))
    }

    func testThereIsNoWheelPowerAtASteadySpeedOrWithTooFewReadings() {
        var steady = AccelerationFit()
        feed(&steady, fromKmh: 90, acceleration: 0, seconds: 3)
        XCTAssertNotNil(steady.current)
        XCTAssertNil(steady.wheelHorsepower(mass: 2132, airDensity: 1))

        var short = AccelerationFit()
        feed(&short, fromKmh: 40, acceleration: 3, seconds: 0.3)
        XCTAssertNil(short.current)
    }

    func testAGapStartsTheFitAfresh() {
        var fit = AccelerationFit()
        feed(&fit, fromKmh: 40, acceleration: 3, seconds: 2)
        XCTAssertNotNil(fit.current)
        fit.add(speedKmh: 80, at: start.addingTimeInterval(10))
        XCTAssertNil(fit.current)
    }

    func testPeaksKeepTheHighest() {
        var peaks = PowerPeaks()
        peaks.note(engineHorsepower: 120, torque: 200, wheelHorsepower: nil)
        peaks.note(engineHorsepower: 180, torque: 190, wheelHorsepower: 140)
        peaks.note(engineHorsepower: nil, torque: nil, wheelHorsepower: 90)
        XCTAssertEqual(peaks.engineHorsepower, 180)
        XCTAssertEqual(peaks.torque, 200)
        XCTAssertEqual(peaks.wheelHorsepower, 140)
        XCTAssertEqual(PowerPeaks(), PowerPeaks())
    }
}
