import XCTest
@testable import OBDCore

final class StandardFieldsTests: XCTestCase {

    func testEveryStandardRequestIsOnTheReadOnlyList() throws {
        for field in StandardFields.all {
            let poll = try XCTUnwrap(Poll(key: field.poll), field.name)
            XCTAssertEqual(poll.service, 0x01, "\(field.name) is not a service 01 request")
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request), field.name)
        }
    }

    func testStandardFieldsAreAddedOnceAfterTheRules() throws {
        let rules = try Rules.bundled()
        let combined = rules.addingStandardFields()

        XCTAssertEqual(combined.fields.count, rules.fields.count + StandardFields.all.count)
        XCTAssertEqual(Array(combined.fields.prefix(rules.fields.count)), rules.fields)
        XCTAssertEqual(combined.polls.suffix(3).map(\.key), ["0133", "0134", "0138"])

        // Adding twice changes nothing, and a name the rules already have wins.
        XCTAssertEqual(combined.addingStandardFields(), combined)
        let own = Field(name: "baro", poll: "2101", byteOffset: 3)
        XCTAssertEqual(Rules(fields: [own]).addingStandardFields().fields, [own] + StandardFields.airFuel)
    }

    func testTheBarometerReadsThroughTheSession() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        let rules = try Rules.bundled().addingStandardFields()
        let result = await session.readBlocks(rules.polls)
        XCTAssertEqual(result.errors, [:])
        XCTAssertEqual(result.blocks["0133"], [0x33, 0x51])
        XCTAssertTrue(transport.sent.contains("0133"))

        let values = rules.decode(result.blocks)
        XCTAssertEqual(values.count, rules.fields.count)
        let kilopascals = try XCTUnwrap(values["baro"])
        XCTAssertEqual(kilopascals, 81, accuracy: 1e-9)

        let shown = ImperialUnits.convert(kilopascals, unit: StandardFields.barometer.unit)
        XCTAssertEqual(shown.unit, "inHg")
        XCTAssertEqual(shown.value, 23.92, accuracy: 0.005)
        await session.stop()
    }

    func testLambdaAndAirFuelRatioComeFromTheAirFuelSensors() async throws {
        func field(_ name: String) throws -> Field {
            try XCTUnwrap(StandardFields.all.first { $0.name == name }, name)
        }
        // 0x8000 is lambda 1: 14.7 to 1.
        XCTAssertEqual(try XCTUnwrap(field("lambda_b1").extract([0x34, 0x80, 0x00, 0x80, 0x00])), 1.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(field("afr_b1").extract([0x34, 0x80, 0x00, 0x80, 0x00])), 14.7, accuracy: 1e-9)
        // Rich, as under boost: lambda 0.80 is 11.76 to 1.
        XCTAssertEqual(try XCTUnwrap(field("lambda_b2").extract([0x38, 0x66, 0x66, 0x7A, 0x00])), 0.8, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(field("afr_b2").extract([0x38, 0x66, 0x66, 0x7A, 0x00])), 11.76, accuracy: 0.001)
        // Lean, as in a fuel cut: the top of the range is just under lambda 2.
        XCTAssertEqual(try XCTUnwrap(field("lambda_b1").extract([0x34, 0xFF, 0xFF, 0x80, 0x00])), 2.0, accuracy: 0.0001)
        // A reply cut short gives nothing.
        XCTAssertNil(try field("lambda_b1").extract([0x34, 0x80]))

        // Through the session, from the demo adapter's steady cruise.
        let session = ELM327Session(transport: DemoAdapter.makeTransport())
        try await session.start()
        let rules = try Rules.bundled().addingStandardFields()
        let values = rules.decode(await session.readBlocks(rules.polls).blocks)
        XCTAssertEqual(try XCTUnwrap(values["lambda_b1"]), 0.9998, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(values["lambda_b2"]), 1.0001, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(values["afr_b1"]), 14.70, accuracy: 0.005)
        XCTAssertEqual(try XCTUnwrap(values["afr_b2"]), 14.70, accuracy: 0.005)
        await session.stop()

        // Shown as they are: neither is a unit the imperial conversion touches.
        XCTAssertEqual(ImperialUnits.convert(14.7, unit: try field("afr_b1").unit).value, 14.7)
        XCTAssertEqual(ImperialUnits.convert(0.85, unit: try field("lambda_b1").unit).value, 0.85)
    }

    func testTheDemoAdapterAnswersOnlyTheStandardRequestsItKnows() {
        // One CAN frame: header 7E8, length 03, then 41 33 51 and padding.
        XCTAssertEqual(DemoAdapter.respond(to: "0133"), "7E80341335100000000")
        XCTAssertEqual(DemoAdapter.respond(to: "010B"), "NO DATA")
    }
}
