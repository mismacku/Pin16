import XCTest
@testable import OBDCore

final class FuelEconomyTests: XCTestCase {

    func testFuelIsAirflowOverLambdaAndTheRatioTimesTheCorrection() {
        // 14.08 g/s of air at lambda 1 burns 1 g/s of fuel.
        XCTAssertEqual(FuelEconomy.gramsPerSecond(airflow: 14.08, lambda: 1, throttle: 30, correction: 1), 1, accuracy: 1e-12)
        // Rich at lambda 0.8 is a quarter more fuel for the same air.
        XCTAssertEqual(FuelEconomy.gramsPerSecond(airflow: 14.08, lambda: 0.8, throttle: 90, correction: 1), 1.25, accuracy: 1e-12)
        XCTAssertEqual(FuelEconomy.gramsPerSecond(airflow: 14.08, lambda: 1, throttle: 30, correction: 1.05), 1.05, accuracy: 1e-12)
    }

    func testLambdaIsTheMeanOfTheBanksPresentOrOne() {
        XCTAssertEqual(FuelEconomy.lambda(from: ["lambda_b1": 0.9, "lambda_b2": 1.0]), 0.95, accuracy: 1e-12)
        XCTAssertEqual(FuelEconomy.lambda(from: ["lambda_b2": 0.85]), 0.85)
        XCTAssertEqual(FuelEconomy.lambda(from: [:]), 1.0)
        // A sensor that is not ready reads nothing believable and is left out.
        XCTAssertEqual(FuelEconomy.lambda(from: ["lambda_b1": 0, "lambda_b2": 0.98]), 0.98)
        XCTAssertEqual(FuelEconomy.lambda(from: ["lambda_b1": 0]), 1.0)
    }

    func testTheFuelIsCutOnTheOverrun() {
        // Sensors pegged lean with the throttle closed: no fuel.
        let coasting: [String: Double] = ["maf": 6, "lambda_b1": 1.99, "lambda_b2": 1.99, "throttle": 14]
        XCTAssertEqual(FuelEconomy.gramsPerSecond(from: coasting, correction: 1), 0)
        // The same lambda with the throttle open is not a fuel cut.
        var open = coasting
        open["throttle"] = 40
        XCTAssertGreaterThan(FuelEconomy.gramsPerSecond(from: open, correction: 1) ?? 0, 0)
        // Lean but short of the limit still burns fuel.
        var lean = coasting
        lean["lambda_b1"] = 1.2
        lean["lambda_b2"] = 1.2
        XCTAssertEqual(FuelEconomy.gramsPerSecond(from: lean, correction: 1) ?? 0, 6 / (1.2 * 14.08), accuracy: 1e-12)
        // No airflow, no estimate.
        XCTAssertNil(FuelEconomy.gramsPerSecond(from: ["throttle": 20], correction: 1))
    }

    func testGallonsAnHourAndInstantMPG() throws {
        // 2,819 g is one gallon: 2819/3600 g/s is a gallon an hour.
        XCTAssertEqual(FuelEconomy.gallonsPerHour(gramsPerSecond: 2819.0 / 3600), 1, accuracy: 1e-12)
        // 60 mph on 3 gal/h is 20 mpg.
        let mpg = try XCTUnwrap(FuelEconomy.instantMPG(speedKmh: 96.56064, gallonsPerHour: 3))
        XCTAssertEqual(mpg, 20, accuracy: 1e-9)
        // Nothing at a standstill; capped when coasting on no fuel.
        XCTAssertNil(FuelEconomy.instantMPG(speedKmh: 0, gallonsPerHour: 0.6))
        XCTAssertEqual(FuelEconomy.instantMPG(speedKmh: 80, gallonsPerHour: 0), FuelEconomy.instantCap)
        XCTAssertEqual(FuelEconomy.instantMPG(speedKmh: 80, gallonsPerHour: 0.1), FuelEconomy.instantCap)
    }

    func testTheWorkedOutValuesAreNeverRequestsAndShowInTheirOwnUnits() throws {
        let worked = [FuelEconomy.instantField, FuelEconomy.rateField, TripComputer.averageField,
                      PowerEstimate.engineField, PowerEstimate.torqueField, PowerEstimate.wheelField]
        XCTAssertEqual(Set(worked.map(\.name)).count, worked.count)
        let rules = try Rules.bundled().addingStandardFields()
        XCTAssertTrue(Set(rules.fields.map(\.name)).isDisjoint(with: worked.map(\.name)))
        XCTAssertEqual(Rules(fields: rules.fields + worked).polls, rules.polls)
        for field in worked {
            XCTAssertNil(Poll(key: field.poll), field.name)
            let shown = ImperialUnits.convert(12.5, unit: field.unit)
            XCTAssertEqual(shown.value, 12.5, field.name)
            XCTAssertEqual(shown.unit, field.unit, field.name)
            XCTAssertTrue(field.note?.hasPrefix("estimated") ?? false, field.name)
        }
    }

    func testNoFuelIsCountedWhileTheEngineIsNotTurning() {
        // Key on, engine off: the airflow meter reads a little, as the truck's does.
        let off: [String: Double] = ["maf": 0.6, "rpm": 0, "throttle": 82]
        XCTAssertEqual(FuelEconomy.gramsPerSecond(from: off, correction: 1), 0)
        // Running, the same airflow is fuel.
        let idle: [String: Double] = ["maf": 0.6, "rpm": 650, "throttle": 18]
        XCTAssertGreaterThan(FuelEconomy.gramsPerSecond(from: idle, correction: 1) ?? 0, 0)
        // Without an engine speed to go by, airflow is taken at its word, as before.
        XCTAssertGreaterThan(FuelEconomy.gramsPerSecond(from: ["maf": 0.6], correction: 1) ?? 0, 0)
    }
}
