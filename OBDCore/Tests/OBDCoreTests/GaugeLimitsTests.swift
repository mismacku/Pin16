import XCTest
@testable import OBDCore

final class GaugeLimitsTests: XCTestCase {

    private func field(_ name: String) throws -> Field {
        let fields = try Rules.bundled().addingStandardFields().fields + [BoostEstimate.field]
        return try XCTUnwrap(fields.first { $0.name == name }, name)
    }

    func testALimitHasThreeLevels() {
        let limit = GaugeLimit(caution: 220, danger: 240)
        XCTAssertEqual(limit.level(219.9), .normal)
        XCTAssertEqual(limit.level(220), .caution)
        XCTAssertEqual(limit.level(239.9), .caution)
        XCTAssertEqual(limit.level(240), .danger)
        XCTAssertEqual(limit.level(-40), .normal)
        XCTAssertLessThan(GaugeLevel.normal, .caution)
        XCTAssertLessThan(GaugeLevel.caution, .danger)
    }

    func testEngineSpeed() {
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 4999), .normal)
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 5000), .caution)
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 5499), .caution)
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 5500), .danger)
    }

    /// The tach is twelve segments to 6,000 rpm, each judged by the speed at its left edge.
    func testTheTachsLastTwoSegmentsAreItsZones() {
        let zones = (0..<12).map { GaugeLimits.level(field: "rpm", shown: 6000 * Double($0) / 12) }
        XCTAssertEqual(zones, Array(repeating: .normal, count: 10) + [.caution, .danger])
    }

    func testTemperaturesAreJudgedInFahrenheit() throws {
        let coolant = try field("coolant")
        XCTAssertEqual(coolant.unit, "C")
        XCTAssertEqual(GaugeLimits.level(for: coolant, value: 84), .normal)      // 183 °F
        XCTAssertEqual(GaugeLimits.level(for: coolant, value: 104), .normal)     // 219.2 °F
        XCTAssertEqual(GaugeLimits.level(for: coolant, value: 105), .caution)    // 221 °F
        XCTAssertEqual(GaugeLimits.level(for: coolant, value: 116), .danger)     // 240.8 °F

        let fluid = try field("atf_temp")
        XCTAssertEqual(GaugeLimits.level(for: fluid, value: 60), .normal)        // 140 °F
        XCTAssertEqual(GaugeLimits.level(for: fluid, value: 105), .caution)      // 221 °F
        XCTAssertEqual(GaugeLimits.level(for: fluid, value: 121), .caution)      // 249.8 °F
        XCTAssertEqual(GaugeLimits.level(for: fluid, value: 122), .danger)       // 251.6 °F
    }

    func testAFieldWithoutLimitsIsAlwaysNormal() throws {
        XCTAssertEqual(GaugeLimits.level(field: "load", shown: 100), .normal)
        XCTAssertEqual(GaugeLimits.level(for: try field("iat"), value: 90), .normal)
        XCTAssertEqual(GaugeLimits.level(field: "no such field", shown: 1e9), .normal)
    }

    func testEveryLimitIsForAFieldTheAppHasAndRisesToDanger() throws {
        for (name, limit) in GaugeLimits.byField {
            _ = try field(name)
            XCTAssertLessThan(limit.caution, limit.danger, name)
        }
    }

    func testTheSampleDriveShowsEachColour() throws {
        let values = SampleDrive.values
        for name in values.keys {
            _ = try field(name)
        }
        func level(_ name: String) throws -> GaugeLevel {
            GaugeLimits.level(for: try field(name), value: try XCTUnwrap(values[name]))
        }
        XCTAssertEqual(try level("rpm"), .caution)
        XCTAssertEqual(try level("coolant"), .caution)
        XCTAssertEqual(try level("atf_temp"), .danger)
        XCTAssertEqual(try level("iat"), .normal)

        let boost = ImperialUnits.convert(try XCTUnwrap(values["boost"]), unit: BoostEstimate.field.unit)
        XCTAssertEqual(boost.unit, "psi")
        XCTAssertEqual(boost.value, 6.2, accuracy: 0.01)
        XCTAssertEqual(ShiftRange.label(bits: Int(try XCTUnwrap(values["gear_bits"]))), "D")
    }
}
