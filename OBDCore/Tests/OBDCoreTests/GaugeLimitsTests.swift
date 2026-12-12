import XCTest
@testable import OBDCore

final class GaugeLimitsTests: XCTestCase {

    /// Every test here is about the starting limits unless it sets its own.
    override func setUp() {
        super.setUp()
        GaugeLimits.setOverrides([:])
    }

    override func tearDown() {
        GaugeLimits.setOverrides([:])
        super.tearDown()
    }

    private func field(_ name: String) throws -> Field {
        let fields = try Rules.bundled().addingStandardFields().fields
            + [BoostEstimate.field, PowerEstimate.engineField, PowerEstimate.torqueField]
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
        XCTAssertEqual(GaugeLimits.level(for: try field("maf"), value: 300), .normal)
        XCTAssertEqual(GaugeLimits.level(field: "no such field", shown: 1e9), .normal)
        XCTAssertNil(GaugeLimits.byField["load"])
    }

    func testIntakeAirHasLimitsAndBoostStartsOff() throws {
        let intake = try field("iat")
        XCTAssertEqual(GaugeLimits.level(for: intake, value: 45), .normal)       // 113 °F
        XCTAssertEqual(GaugeLimits.level(for: intake, value: 66), .caution)      // 150.8 °F
        XCTAssertEqual(GaugeLimits.level(for: intake, value: 77), .danger)       // 170.6 °F

        XCTAssertNil(GaugeLimits.byField["boost"])
        XCTAssertEqual(GaugeLimits.level(field: "boost", shown: 30), .normal)
        let boost = try XCTUnwrap(GaugeLimits.defaultSetting(for: "boost"))
        XCTAssertFalse(boost.isOn)
        XCTAssertTrue(boost.limit.isValid)
    }

    func testTheOwnersLimitsReplaceTheDefaults() throws {
        GaugeLimits.setOverrides([
            "rpm": GaugeLimitSetting(caution: 4500, danger: 5000, isOn: true),
            "boost": GaugeLimitSetting(caution: 5, danger: 7, isOn: true),
            "coolant": GaugeLimitSetting(caution: 220, danger: 240, isOn: false),
        ])
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 4600), .caution)
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 5000), .danger)
        XCTAssertEqual(GaugeLimits.byField["rpm"], GaugeLimit(caution: 4500, danger: 5000))

        let boost = try field("boost")
        XCTAssertEqual(GaugeLimits.level(for: boost, value: 42.75), .caution)    // 6.2 psi
        XCTAssertEqual(GaugeLimits.level(for: boost, value: 50), .danger)        // 7.3 psi

        XCTAssertNil(GaugeLimits.byField["coolant"])
        XCTAssertEqual(GaugeLimits.level(field: "coolant", shown: 300), .normal)
        // Untouched readings keep their starting limits.
        XCTAssertEqual(GaugeLimits.level(field: "atf_temp", shown: 250), .danger)

        GaugeLimits.setOverrides([:])
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 4600), .normal)
        XCTAssertEqual(GaugeLimits.level(field: "coolant", shown: 300), .danger)
    }

    func testBadStoredLimitsAreLeftOut() {
        GaugeLimits.setOverrides([
            "rpm": GaugeLimitSetting(caution: 6000, danger: 5000, isOn: true),
            "load": GaugeLimitSetting(caution: 80, danger: 90, isOn: true),
            "iat": GaugeLimitSetting(caution: .nan, danger: 170, isOn: true),
        ])
        XCTAssertTrue(GaugeLimits.overrides.isEmpty)
        XCTAssertEqual(GaugeLimits.level(field: "rpm", shown: 5000), .caution)
        XCTAssertEqual(GaugeLimits.level(field: "load", shown: 100), .normal)
    }

    func testLimitSettingsSurviveBeingStored() throws {
        let stored = ["iat": GaugeLimitSetting(caution: 140, danger: 160, isOn: false)]
        let data = try JSONEncoder().encode(stored)
        XCTAssertEqual(try JSONDecoder().decode([String: GaugeLimitSetting].self, from: data), stored)
    }

    func testEveryLimitIsForAFieldTheAppHasAndRisesToDanger() throws {
        for (name, setting) in GaugeLimits.defaults {
            _ = try field(name)
            XCTAssertLessThan(setting.caution, setting.danger, name)
        }
        XCTAssertEqual(Set(GaugeLimits.fields).count, GaugeLimits.defaults.count)
        XCTAssertEqual(Set(GaugeLimits.byField.keys), ["rpm", "coolant", "atf_temp", "iat"])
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

        // The torque is the power's at the engine speed shown beside it.
        let power = try XCTUnwrap(values[PowerEstimate.engineField.name])
        let rpm = try XCTUnwrap(values["rpm"])
        let torque = try XCTUnwrap(PowerEstimate.torque(horsepower: power, rpm: rpm))
        XCTAssertEqual(try XCTUnwrap(values[PowerEstimate.torqueField.name]), torque, accuracy: 1)
    }
}
