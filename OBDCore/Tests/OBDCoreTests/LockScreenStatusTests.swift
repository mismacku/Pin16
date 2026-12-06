import XCTest
@testable import OBDCore

final class LockScreenStatusTests: XCTestCase {

    private var fields: [Field] = []
    private let limits: [String: GaugeLimit] = [
        "coolant": GaugeLimit(caution: 220, danger: 240),
        "atf_temp": GaugeLimit(caution: 220, danger: 250),
        "iat": GaugeLimit(caution: 150, danger: 170),
    ]

    override func setUpWithError() throws {
        fields = try Rules.bundled().addingStandardFields().fields
    }

    private func status(_ values: [String: Double], marks: Int = 0, alarm: String? = nil) -> LockScreenStatus {
        LockScreenStatus.make(values: values, fields: fields, limits: limits, marks: marks, alarm: alarm)
    }

    func testTheThreeTemperaturesInOrderWithShortTitles() {
        let shown = status(["coolant": 90, "atf_temp": 80, "iat": 25])
        XCTAssertEqual(shown.readings.map(\.title), ["Coolant", "Trans", "Intake"])
        XCTAssertEqual(shown.readings.map(\.field), ["coolant", "atf_temp", "iat"])
    }

    func testValuesAreWholeDegreesFahrenheit() {
        // 90 °C = 194 °F; 80.4 °C = 176.72 °F; 25 °C = 77 °F.
        let shown = status(["coolant": 90, "atf_temp": 80.4, "iat": 25])
        XCTAssertEqual(shown.readings.map(\.value), ["194", "177", "77"])
        XCTAssertEqual(Set(shown.readings.map(\.unit)), ["°F"])
    }

    func testBelowFreezingKeepsItsSign() {
        // -30 °C = -22 °F.
        XCTAssertEqual(status(["iat": -30]).reading("iat")?.value, "-22")
    }

    func testAMissingOrBrokenReadingIsADash() {
        let shown = status(["coolant": .nan, "iat": .infinity])
        for reading in shown.readings {
            XCTAssertEqual(reading.value, LockScreenStatus.noReading)
            XCTAssertFalse(reading.hasReading)
            XCTAssertEqual(reading.level, .normal)
            XCTAssertEqual(reading.unit, "°F")
        }
        XCTAssertEqual(LockScreenStatus.empty.readings.count, 3)
        XCTAssertTrue(LockScreenStatus.empty.readings.allSatisfy { !$0.hasReading })
    }

    func testAFieldTheRulesDoNotHaveIsADash() {
        let shown = LockScreenStatus.make(values: ["atf_temp": 100], fields: [], limits: limits, marks: 0, alarm: nil)
        XCTAssertEqual(shown.compact?.value, LockScreenStatus.noReading)
    }

    func testLevelsComeFromTheLimitsInFahrenheit() {
        // Transmission fluid: 104 °C = 219.2 °F (normal), 105 °C = 221 °F (caution),
        // 121.2 °C = 250.16 °F (danger).
        XCTAssertEqual(status(["atf_temp": 104]).compact?.level, .normal)
        XCTAssertEqual(status(["atf_temp": 105]).compact?.level, .caution)
        XCTAssertEqual(status(["atf_temp": 121.2]).compact?.level, .danger)
        XCTAssertEqual(status(["atf_temp": 121.2, "coolant": 90]).worstLevel, .danger)
    }

    func testAFieldWithoutLimitsIsNormal() {
        let shown = LockScreenStatus.make(values: ["coolant": 130], fields: fields, limits: [:], marks: 0, alarm: nil)
        XCTAssertEqual(shown.reading("coolant")?.level, .normal)
    }

    func testTheCompactFigureIsTransmissionFluid() {
        XCTAssertEqual(status(["atf_temp": 100]).compact?.title, "Trans")
    }

    func testMarksAndAlarm() {
        let shown = status([:], marks: 3, alarm: " Transmission fluid 255 °F ")
        XCTAssertEqual(shown.marks, 3)
        XCTAssertEqual(shown.alarm, "Transmission fluid 255 °F")
        XCTAssertNil(status([:], alarm: "  ").alarm)
        XCTAssertEqual(status([:], marks: -1).marks, 0)
    }

    func testSpokenWords() {
        XCTAssertEqual(status(["atf_temp": 80]).compact?.spoken, "Trans 176 °F")
        XCTAssertEqual(status(["atf_temp": 121.2]).compact?.spoken, "Trans 250 °F, hot")
        XCTAssertEqual(status([:]).compact?.spoken, "Trans, no reading")
    }

    func testRoundTripsThroughJSONAndStaysSmall() throws {
        let shown = status(["coolant": 120, "atf_temp": 105, "iat": 30], marks: 12, alarm: "Coolant 248 °F")
        let data = try JSONEncoder().encode(shown)
        XCTAssertEqual(try JSONDecoder().decode(LockScreenStatus.self, from: data), shown)
        // A Live Activity's data may not exceed 4 KB, the recording's name included.
        XCTAssertLessThan(data.count, 1024)
    }

    func testTheDemoDriveGivesFigures() {
        let shown = status(DemoDrive.values(at: 10))
        XCTAssertTrue(shown.readings.allSatisfy(\.hasReading))
    }
}
