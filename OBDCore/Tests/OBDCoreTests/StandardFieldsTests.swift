import XCTest
@testable import OBDCore

final class StandardFieldsTests: XCTestCase {

    func testEveryStandardRequestIsOnTheReadOnlyList() throws {
        for field in StandardFields.all {
            let poll = try XCTUnwrap(Poll(key: field.poll), field.name)
            XCTAssertTrue([0x01, 0x06].contains(poll.service), "\(field.name) is not a service 01 or 06 request")
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request), field.name)
        }
    }

    func testStandardFieldsAreAddedOnceAfterTheRules() throws {
        let rules = try Rules.bundled()
        let combined = rules.addingStandardFields()

        XCTAssertEqual(combined.fields.count, rules.fields.count + StandardFields.all.count)
        XCTAssertEqual(Array(combined.fields.prefix(rules.fields.count)), rules.fields)
        XCTAssertEqual(combined.polls.suffix(18).map(\.key), [
            "0133", "0134", "0138",
            "06A1", "06A2", "06A3", "06A4", "06A5", "06A6", "06A7",
            "0106", "0107", "0108", "0109", "012E", "0153", "0149", "0143",
        ])
        // With no recording running the link reads the same blocks as before.
        XCTAssertEqual(combined.livePolls.suffix(3).map(\.key), ["0133", "0134", "0138"])
        XCTAssertEqual(Set(combined.polls).subtracting(combined.livePolls), StandardFields.recordingOnlyPolls)

        // Adding twice changes nothing, and a name the rules already have wins.
        XCTAssertEqual(combined.addingStandardFields(), combined)
        let own = Field(name: "baro", poll: "2101", byteOffset: 3)
        XCTAssertEqual(Rules(fields: [own]).addingStandardFields().fields,
                       [own] + StandardFields.airFuel + StandardFields.recordingOnly)
    }

    func testOnlyTheNewGroupsAreLeftToRecordings() {
        XCTAssertEqual(StandardFields.recordingOnly.count, 22)
        XCTAssertTrue(StandardFields.isRecordingOnly("misfires_cyl3"))
        XCTAssertTrue(StandardFields.isRecordingOnly("std_long_trim_b2"))
        XCTAssertFalse(StandardFields.isRecordingOnly("baro"))
        XCTAssertFalse(StandardFields.isRecordingOnly("lambda_b1"))
        XCTAssertFalse(StandardFields.isRecordingOnly("trim_b1"))
        // Every block they need is one a recording can ask for.
        let groups = Set(CaptureGroups.all.flatMap(\.polls))
        XCTAssertTrue(StandardFields.recordingOnlyPolls.isSubset(of: groups))
    }

    func testTheMisfireCountsComeFromBothRecords() throws {
        func field(_ name: String) throws -> Field {
            try XCTUnwrap(StandardFields.all.first { $0.name == name }, name)
        }
        // Made up, in the truck's layout: test 0B (ten-drive average) then test 0C (this
        // drive), each monitor, test, scaling id 24, value, minimum 0, maximum FFFF.
        let cylinder3 = bytes("a40b2400020000ffff" + "a40c2400050000ffff")
        XCTAssertEqual(try field("misfires_cyl3").extract(cylinder3), 5)
        XCTAssertEqual(try field("misfires_avg_cyl3").extract(cylinder3), 2)
        let all = bytes("a10b2400000000ffff" + "a10c2401020000ffff")
        XCTAssertEqual(try field("misfires").extract(all), 258)
        XCTAssertEqual(try field("misfires_avg").extract(all), 0)
        // A reply with only the first record holds no count for this drive.
        XCTAssertNil(try field("misfires_cyl3").extract(bytes("a40b2400020000ffff")))

        // Each cylinder's fields read their own monitor.
        for cylinder in 1...6 {
            let monitor = String(format: "06%02X", 0xA1 + cylinder)
            XCTAssertEqual(try field("misfires_cyl\(cylinder)").poll, monitor)
            XCTAssertEqual(try field("misfires_avg_cyl\(cylinder)").poll, monitor)
        }
        XCTAssertEqual(try field("misfires").poll, "06A1")
    }

    func testTheOtherStandardGroupsDecode() throws {
        func value(_ name: String, _ hex: String) throws -> Double {
            let field = try XCTUnwrap(StandardFields.all.first { $0.name == name }, name)
            return try XCTUnwrap(field.extract(bytes(hex)), name)
        }
        // Trims: 128 is 0%, 115 is -10.2%, 140 is +9.4%.
        XCTAssertEqual(try value("std_short_trim_b1", "0680"), 0, accuracy: 1e-9)
        XCTAssertEqual(try value("std_long_trim_b1", "0773"), -10.15625, accuracy: 1e-9)
        XCTAssertEqual(try value("std_short_trim_b2", "088c"), 9.375, accuracy: 1e-9)
        XCTAssertEqual(try value("std_long_trim_b2", "0900"), -100, accuracy: 1e-9)
        // Purge and pedal: 255 is 100%.
        XCTAssertEqual(try value("evap_purge", "2eff"), 100, accuracy: 1e-9)
        XCTAssertEqual(try value("pedal_d", "4933"), 20, accuracy: 1e-9)
        // Vapor pressure in 1/200 kPa: 0x4F1A is 101.25 kPa.
        XCTAssertEqual(try value("evap_pressure", "534f1a"), 101.25, accuracy: 1e-9)
        // Absolute load runs past 100% under boost: 0x0132 is 120%.
        XCTAssertEqual(try value("load_abs", "430132"), 120, accuracy: 1e-9)
    }

    func testTheBarometerReadsThroughTheSession() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        let rules = try Rules.bundled().addingStandardFields()
        let result = await session.readBlocks(rules.livePolls)
        XCTAssertEqual(result.errors, [:])
        XCTAssertEqual(result.blocks["0133"], [0x33, 0x51])
        XCTAssertTrue(transport.sent.contains("0133"))

        let values = rules.decode(result.blocks)
        XCTAssertEqual(values.count, rules.fields.count - StandardFields.recordingOnly.count)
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

    private func bytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            out.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return out
    }
}
