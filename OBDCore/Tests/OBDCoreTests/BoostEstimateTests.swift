import XCTest
@testable import OBDCore

final class BoostEstimateTests: XCTestCase {

    func testManifoldPressureFollowsTheGasLaw() throws {
        // The demo pass: 29 g/s at 30 °C and 3,942.75 rpm.
        let cruising = try XCTUnwrap(
            BoostEstimate.manifoldPressure(airflow: 29, intakeTemperature: 30, rpm: 3942.75))
        XCTAssertEqual(cruising, 25.887, accuracy: 0.001)

        // Twice the air at the same speed and temperature is twice the pressure.
        let doubled = try XCTUnwrap(
            BoostEstimate.manifoldPressure(airflow: 58, intakeTemperature: 30, rpm: 3942.75))
        XCTAssertEqual(doubled, 2 * cruising, accuracy: 1e-9)

        // The same air at twice the speed is half the pressure.
        let faster = try XCTUnwrap(
            BoostEstimate.manifoldPressure(airflow: 29, intakeTemperature: 30, rpm: 7885.5))
        XCTAssertEqual(faster, cruising / 2, accuracy: 1e-9)
    }

    func testBoostIsManifoldPressureLessBarometer() throws {
        // Part throttle: well under barometric pressure, so vacuum.
        let cruising = try XCTUnwrap(
            BoostEstimate.boost(from: ["maf": 29, "iat": 30, "rpm": 3942.75, "baro": 81]))
        XCTAssertEqual(cruising, -55.113, accuracy: 0.001)

        // A lot of air for the speed: above barometric pressure, so boost.
        let pulling = try XCTUnwrap(
            BoostEstimate.boost(from: ["maf": 200, "iat": 40, "rpm": 5000, "baro": 81]))
        XCTAssertEqual(pulling, 64.426, accuracy: 0.001)
    }

    func testThereIsNoEstimateWithoutEveryInputOrWithTheEngineStopped() {
        let complete: [String: Double] = ["maf": 29, "iat": 30, "rpm": 3942.75, "baro": 81]
        for missing in complete.keys {
            var values = complete
            values[missing] = nil
            XCTAssertNil(BoostEstimate.boost(from: values), "without \(missing)")
        }
        XCTAssertNil(BoostEstimate.boost(from: ["maf": 0, "iat": 30, "rpm": 0, "baro": 81]))
        XCTAssertNil(BoostEstimate.manifoldPressure(airflow: -1, intakeTemperature: 30, rpm: 2000))
    }

    func testItIsShownInPsi() throws {
        let shown = ImperialUnits.convert(-55.113, unit: BoostEstimate.field.unit)
        XCTAssertEqual(shown.unit, "psi")
        XCTAssertEqual(shown.value, -7.993, accuracy: 0.001)

        let boost = ImperialUnits.convert(64.426, unit: BoostEstimate.field.unit)
        XCTAssertEqual(boost.value, 9.344, accuracy: 0.001)
    }

    func testTheEstimateIsNeverARequest() throws {
        // It is worked out on the phone: nothing is sent for it.
        XCTAssertNil(Poll(key: BoostEstimate.field.poll))
        let rules = try Rules.bundled().addingStandardFields()
        let withEstimate = Rules(fields: rules.fields + [BoostEstimate.field])
        XCTAssertEqual(withEstimate.polls, rules.polls)
        XCTAssertNil(withEstimate.decode(["2101": [0x01, 0x02]])["boost"])
    }
}
