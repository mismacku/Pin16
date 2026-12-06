import XCTest
@testable import OBDCore

final class GaugeScaleTests: XCTestCase {

    func testEngineSpeedAsAShareOfTheScale() {
        XCTAssertEqual(TachScale.fraction(rpm: 0), 0)
        XCTAssertEqual(TachScale.fraction(rpm: 3000), 0.5)
        XCTAssertEqual(TachScale.fraction(rpm: 6000), 1)
        XCTAssertEqual(TachScale.fraction(rpm: 7200), 1, "past the top stays at the top")
        XCTAssertEqual(TachScale.fraction(rpm: -50), 0)
        XCTAssertEqual(TachScale.fraction(rpm: .nan), 0)
    }

    func testTheTachZonesFollowTheLimits() throws {
        let zones = try XCTUnwrap(TachScale.zones(limit: GaugeLimit(caution: 5000, danger: 5500)))
        XCTAssertEqual(zones.caution, 5000.0 / 6000, accuracy: 1e-9)
        XCTAssertEqual(zones.danger, 5500.0 / 6000, accuracy: 1e-9)
        XCTAssertNil(TachScale.zones(limit: nil), "no zones when the limits are off")

        // Limits past the top of the scale leave no zone to draw, and stay in order.
        let high = try XCTUnwrap(TachScale.zones(limit: GaugeLimit(caution: 6500, danger: 7000)))
        XCTAssertEqual(high.caution, 1)
        XCTAssertEqual(high.danger, 1)
        let crossed = try XCTUnwrap(TachScale.zones(limit: GaugeLimit(caution: 5800, danger: 5200)))
        XCTAssertLessThanOrEqual(crossed.caution, crossed.danger)
    }

    func testTheLimitsSitAtTheSamePlacesOnEveryBar() {
        for limit in [GaugeLimit(caution: 220, danger: 240), GaugeLimit(caution: 220, danger: 250), GaugeLimit(caution: 150, danger: 170)] {
            XCTAssertEqual(RangeScale.position(shown: limit.caution, limit: limit), 0.72, accuracy: 1e-9)
            XCTAssertEqual(RangeScale.position(shown: limit.danger, limit: limit), 0.86, accuracy: 1e-9)
        }
    }

    func testAReadingIsPlacedBetweenTheEnds() {
        let coolant = GaugeLimit(caution: 220, danger: 240)
        let ends = RangeScale.bounds(for: coolant)
        XCTAssertEqual(ends.high, 260)
        XCTAssertEqual(ends.low, 260 - 20 / 0.14, accuracy: 1e-9)

        // A warm engine sits in the middle of the bar, well short of the zones.
        let warm = RangeScale.position(shown: 183, limit: coolant)
        XCTAssertGreaterThan(warm, 0.35)
        XCTAssertLessThan(warm, 0.6)
        XCTAssertEqual(RangeScale.position(shown: 40, limit: coolant), 0, "a cold engine is at the left end")
        XCTAssertEqual(RangeScale.position(shown: 300, limit: coolant), 1)
        XCTAssertEqual(RangeScale.position(shown: .nan, limit: coolant), 0)
    }

    func testLimitsOutOfOrderGiveNoScale() {
        let crossed = GaugeLimit(caution: 240, danger: 220)
        XCTAssertEqual(RangeScale.position(shown: 230, limit: crossed), 0)
        let same = GaugeLimit(caution: 220, danger: 220)
        XCTAssertEqual(RangeScale.position(shown: 230, limit: same), 0)
    }
}
