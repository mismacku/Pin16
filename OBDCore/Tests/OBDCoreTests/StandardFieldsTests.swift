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
        XCTAssertEqual(combined.polls.last?.key, "0133")

        // Adding twice changes nothing, and a name the rules already have wins.
        XCTAssertEqual(combined.addingStandardFields(), combined)
        let own = Field(name: "baro", poll: "2101", byteOffset: 3)
        XCTAssertEqual(Rules(fields: [own]).addingStandardFields().fields, [own])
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
        XCTAssertEqual(values.count, 31)
        let kilopascals = try XCTUnwrap(values["baro"])
        XCTAssertEqual(kilopascals, 81, accuracy: 1e-9)

        let shown = ImperialUnits.convert(kilopascals, unit: StandardFields.barometer.unit)
        XCTAssertEqual(shown.unit, "inHg")
        XCTAssertEqual(shown.value, 23.92, accuracy: 0.005)
        await session.stop()
    }

    func testTheDemoAdapterAnswersOnlyTheStandardRequestsItKnows() {
        // One CAN frame: header 7E8, length 03, then 41 33 51 and padding.
        XCTAssertEqual(DemoAdapter.respond(to: "0133"), "7E80341335100000000")
        XCTAssertEqual(DemoAdapter.respond(to: "010B"), "NO DATA")
    }
}
