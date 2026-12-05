import XCTest
@testable import OBDCore

final class ModelledValuesTests: XCTestCase {

    /// Key on after a night parked, as the truck reported it: the catalysts "at" 660 °C.
    private let keyOn: [String: Double] = [
        "rpm": 0, "runtime": 0, "coolant": 16, "cat_temp_1": 660.6, "cat_temp_2": 660.6,
    ]

    func testAStoppedEnginesCatalystFiguresAreLeftOut() {
        XCTAssertFalse(ModelledValues.areLive(in: keyOn))
        let shown = ModelledValues.withoutStale(keyOn)
        XCTAssertNil(shown["cat_temp_1"])
        XCTAssertNil(shown["cat_temp_2"])
        // Nothing else is touched.
        XCTAssertEqual(shown["coolant"], 16)
        XCTAssertEqual(shown["rpm"], 0)
        XCTAssertEqual(shown.count, keyOn.count - 2)
    }

    func testTheyStayOutWhileCrankingAndForTheFirstSeconds() {
        var values = keyOn
        values["rpm"] = 170
        XCTAssertFalse(ModelledValues.areLive(in: values))
        values["rpm"] = 1292
        values["runtime"] = 3
        XCTAssertFalse(ModelledValues.areLive(in: values))
        XCTAssertNil(ModelledValues.withoutStale(values)["cat_temp_1"])
    }

    func testTheyComeBackOnceTheEngineHasRunLongEnough() {
        var values = keyOn
        values["rpm"] = 1266
        values["runtime"] = ModelledValues.settlingSeconds
        values["cat_temp_1"] = 39.0
        XCTAssertTrue(ModelledValues.areLive(in: values))
        XCTAssertEqual(ModelledValues.withoutStale(values), values)
    }

    func testWithoutARunTimeARunningEngineIsEnough() {
        XCTAssertTrue(ModelledValues.areLive(in: ["rpm": 800, "cat_temp_1": 400]))
        XCTAssertFalse(ModelledValues.areLive(in: ["cat_temp_1": 400]))
    }

    func testTheDemoPassShowsItsCatalystTemperatures() async throws {
        let session = ELM327Session(transport: DemoAdapter.makeTransport())
        try await session.start()
        let rules = try Rules.bundled()
        let values = rules.decode(await session.readBlocks(rules.polls).blocks)
        XCTAssertTrue(ModelledValues.areLive(in: values))
        XCTAssertNotNil(ModelledValues.withoutStale(values)["cat_temp_1"])
        await session.stop()
    }
}
