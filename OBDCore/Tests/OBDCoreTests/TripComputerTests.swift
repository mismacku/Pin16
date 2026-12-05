import XCTest
@testable import OBDCore

final class TripComputerTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func sample(_ seconds: Double, _ kmh: Double, gph: Double? = 2, running: Bool = true) -> TripComputer.Sample {
        TripComputer.Sample(time: start.addingTimeInterval(seconds), speedKmh: kmh, gallonsPerHour: gph, engineRunning: running)
    }

    func testAnHourAtSixtyOnThreeGallonsIsSixtyMilesAtTwentyMPG() throws {
        var trip = TripComputer(started: start)
        // Ten replies a second for an hour.
        for step in 0...36_000 {
            trip.add(sample(Double(step) / 10, 96.56064, gph: 3))
        }
        XCTAssertEqual(trip.miles, 60, accuracy: 1e-6)
        XCTAssertEqual(trip.gallons, 3, accuracy: 1e-6)
        XCTAssertEqual(trip.movingSeconds, 3600, accuracy: 1e-6)
        XCTAssertEqual(trip.idleSeconds, 0)
        XCTAssertEqual(try XCTUnwrap(trip.averageMPG), 20, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(trip.averageMPH), 60, accuracy: 1e-6)
    }

    func testIntervalsAreTrapezoids() {
        var trip = TripComputer(started: start)
        trip.add(sample(0, 0, gph: 1))
        trip.add(sample(1, 36, gph: 3))
        // Mean of 0 and 10 m/s for a second: 5 m. Mean of 1 and 3 gal/h for a second.
        XCTAssertEqual(trip.miles, 5 / 1609.344, accuracy: 1e-12)
        XCTAssertEqual(trip.gallons, 2.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(trip.movingSeconds, 1)
    }

    func testIdleIsTheEngineRunningWithTheTruckStill() {
        var trip = TripComputer(started: start)
        trip.add(sample(0, 0, gph: 0.6))
        trip.add(sample(1, 0, gph: 0.6))
        trip.add(sample(2, 0, gph: 0.6))
        trip.add(sample(3, 0, gph: 0, running: false))
        XCTAssertEqual(trip.idleSeconds, 2)
        XCTAssertEqual(trip.movingSeconds, 0)
        XCTAssertEqual(trip.gallons, 0.6 * 2 / 3600 + 0.3 / 3600, accuracy: 1e-12)
        XCTAssertNil(trip.averageMPG)
        XCTAssertNil(trip.averageMPH)
    }

    func testAGapOfMoreThanTwoSecondsIsLeftOut() {
        var trip = TripComputer(started: start)
        trip.add(sample(0, 36))
        trip.add(sample(1, 36))
        trip.add(sample(5, 36)) // the link dropped for four seconds
        trip.add(sample(6, 36))
        XCTAssertEqual(trip.movingSeconds, 2)
        XCTAssertEqual(trip.miles, 20 / 1609.344, accuracy: 1e-12)
        // A reading out of order adds nothing.
        trip.add(sample(5.5, 36))
        XCTAssertEqual(trip.movingSeconds, 2)
    }

    func testFuelIsOnlyAddedWhereBothEndsHaveIt() {
        var trip = TripComputer(started: start)
        trip.add(sample(0, 36, gph: nil))
        trip.add(sample(1, 36, gph: 2))
        trip.add(sample(2, 36, gph: 2))
        XCTAssertEqual(trip.gallons, 2.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(trip.movingSeconds, 2)
    }

    func testItIsKeptButNotTheReadingBefore() throws {
        var trip = TripComputer(started: start)
        trip.add(sample(0, 36))
        trip.add(sample(1, 36))
        let saved = try JSONEncoder().encode(trip)
        var restored = try JSONDecoder().decode(TripComputer.self, from: saved)
        XCTAssertEqual(restored.miles, trip.miles)
        XCTAssertEqual(restored.gallons, trip.gallons)
        XCTAssertEqual(restored.started, start)
        // After a launch the first reading only starts the next interval.
        restored.add(sample(1.5, 36))
        XCTAssertEqual(restored.movingSeconds, 1)
    }
}

final class DriveFormatTests: XCTestCase {

    func testValuesClocksAndPasses() {
        XCTAssertEqual(DriveFormat.value(12.345, decimals: 1, unit: "mpg"), "12.3 mpg")
        XCTAssertEqual(DriveFormat.value(3, decimals: 0, unit: "hp"), "3 hp")
        XCTAssertEqual(DriveFormat.value(nil, decimals: 1, unit: "mpg"), DriveFormat.none)
        XCTAssertEqual(DriveFormat.value(.infinity, decimals: 1, unit: "mpg"), DriveFormat.none)
        XCTAssertEqual(DriveFormat.clock(42.9), "0:42")
        XCTAssertEqual(DriveFormat.clock(725), "12:05")
        XCTAssertEqual(DriveFormat.clock(3723), "1:02:03")
        XCTAssertEqual(DriveFormat.clock(-5), "0:00")
        XCTAssertEqual(DriveFormat.pass(.init(seconds: 14.184, trapMPH: 126.94)), "14.18 s at 126.9 mph")
        XCTAssertEqual(DriveFormat.pass(nil), DriveFormat.none)
    }
}
