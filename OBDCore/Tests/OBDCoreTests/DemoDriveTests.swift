import XCTest
@testable import OBDCore

final class DemoDriveTests: XCTestCase {

    func testAFieldPutIntoAReplyReadsBackTheSame() throws {
        let rules = try Rules.bundled()
        for field in rules.fields {
            guard let hex = DemoAdapter.capturedBlocks[Poll(key: field.poll)?.key ?? ""],
                  var reply = DemoAdapter.bytes(fromHex: hex),
                  let captured = field.extract(reply) else { continue }
            // One raw step up from what was captured: what any field can hold exactly.
            let step = abs(field.scale ?? 1) == 0 ? 1 : abs(field.scale ?? 1)
            let value = captured + step
            field.put(value, into: &reply)
            XCTAssertEqual(field.extract(reply) ?? .nan, value, accuracy: step / 2, field.name)
        }
    }

    func testPuttingAValueTouchesOnlyTheFieldsOwnBytes() {
        let field = Field(name: "x", poll: "2101", byteOffset: 2, width: 2, bigEndian: true, scale: 0.25)
        var reply: [UInt8] = [0x01, 0xEE, 0x00, 0x00, 0xEE]
        field.put(1000, into: &reply)
        XCTAssertEqual(reply, [0x01, 0xEE, 0x0F, 0xA0, 0xEE])
        // Out of range is held at the field's limit, and a reply too short is left alone.
        field.put(1_000_000, into: &reply)
        XCTAssertEqual(reply, [0x01, 0xEE, 0xFF, 0xFF, 0xEE])
        var short: [UInt8] = [0x01, 0xEE, 0x00]
        field.put(1000, into: &short)
        XCTAssertEqual(short, [0x01, 0xEE, 0x00])
    }

    func testASignedFieldTakesANegativeValue() {
        let field = Field(name: "x", poll: "2103", byteOffset: 1, width: 1, scale: 0.5, isSigned: true)
        var reply: [UInt8] = [0x03, 0x00]
        field.put(-10, into: &reply)
        XCTAssertEqual(reply, [0x03, 0xEC])
        XCTAssertEqual(field.extract(reply), -10)
    }

    func testTheDriveCruisesThenPullsThroughTwoGearsThenComesBack() {
        let cruise = DemoDrive.values(at: 4)
        XCTAssertEqual(cruise["gear_commanded"], 4)
        XCTAssertEqual(cruise["lockup"], 1)
        // The pedal's sensor reads 15.7 released and 76.5 on the floor: 14% down is 24.2.
        XCTAssertEqual(cruise["accel_pedal"] ?? 0, 24.21, accuracy: 0.01)
        XCTAssertEqual(cruise["rpm"] ?? 0, 2055, accuracy: 5)

        let second = DemoDrive.values(at: 10)
        XCTAssertEqual(second["gear_commanded"], 2)
        XCTAssertEqual(second["accel_pedal"], 76.5)
        XCTAssertEqual(second["lockup"], 0)
        XCTAssertEqual(second["short_trim_b1"], 0)

        let third = DemoDrive.values(at: 16.7)
        XCTAssertEqual(third["gear_commanded"], 3)
        XCTAssertGreaterThan(third["rpm"] ?? 0, 5200)
        XCTAssertGreaterThan(third["iat"] ?? 0, 44)

        let coast = DemoDrive.values(at: 25)
        XCTAssertEqual(coast["accel_pedal"], 15.7)
        XCTAssertEqual(coast["gear_commanded"], 5)

        // It is a loop: the end meets the start.
        let end = DemoDrive.values(at: DemoDrive.loopSeconds - 0.01)
        let start = DemoDrive.values(at: DemoDrive.loopSeconds + 0.01)
        XCTAssertEqual(end["rpm"] ?? 0, start["rpm"] ?? 1, accuracy: 20)
        XCTAssertEqual(end["lockup"], start["lockup"])
        XCTAssertEqual(DemoDrive.values(at: 4), DemoDrive.values(at: 4 + DemoDrive.loopSeconds))
    }

    func testThePullMakesBoostAsTheBoostEstimateReadsIt() {
        func boostPsi(at t: Double) -> Double {
            var values = DemoDrive.values(at: t)
            values[StandardFields.barometer.name] = 81
            return (BoostEstimate.boost(from: values) ?? .nan) / 6.894757
        }
        XCTAssertLessThan(boostPsi(at: 4), -5)
        XCTAssertGreaterThan(boostPsi(at: 16.7), 6)
        XCTAssertLessThan(boostPsi(at: 16.7), 8)
        XCTAssertLessThan(boostPsi(at: 25), -6)
    }

    func testTheShiftDropsTheEngineSpeedAndTheRoadSpeedKeepsClimbing() {
        let before = DemoDrive.values(at: 11.39)
        let after = DemoDrive.values(at: 11.95)
        XCTAssertGreaterThan(before["rpm"] ?? 0, 5300)
        XCTAssertLessThan(after["rpm"] ?? 9999, 3900)
        XCTAssertGreaterThan(after["speed"] ?? 0, before["speed"] ?? 0)
    }

    func testADrivingDemoAdapterAnswersWithTheDrivesBlocks() async throws {
        let rules = try Rules.bundled()
        let blocks = DemoDrive.blocks(at: 10, rules: rules)
        let decoded = rules.decode(blocks)
        XCTAssertEqual(decoded["gear_commanded"], 2)
        XCTAssertEqual(decoded["accel_pedal"] ?? 0, 76.5, accuracy: 0.5)
        XCTAssertEqual(decoded["rpm"] ?? 0, DemoDrive.values(at: 10)["rpm"] ?? 1, accuracy: 30)
        // A block the drive says nothing about is left to the captured pass.
        XCTAssertNil(blocks["21AD"])

        let session = ELM327Session(transport: DemoAdapter.makeTransport(driving: true))
        try await session.start()
        let result = await session.readBlocks(rules.polls)
        let live = rules.decode(result.blocks)
        // Just after it is made the drive is at its cruise, not the captured pass.
        XCTAssertEqual(live["rpm"] ?? 0, 2055, accuracy: 30)
        XCTAssertNotNil(live["cam_advance_b1"])

        // Without `driving` it is the captured pass, as before.
        let plain = ELM327Session(transport: DemoAdapter.makeTransport())
        try await plain.start()
        let captured = rules.decode(await plain.readBlocks(rules.polls).blocks)
        XCTAssertEqual(captured["rpm"] ?? 0, 3943, accuracy: 1)
    }

    func testTheDriveReadsBackAsARecordingMadeAtTheEngineBlocksPace() throws {
        let rules = try Rules.bundled().addingStandardFields()
        let reading = try DemoDrive.reading(seconds: 20, rules: rules)
        XCTAssertEqual(reading.meta?.pace, "2101")
        // About seven rows a second, after the opening pass.
        XCTAssertEqual(Double(reading.rows.count), 20 * 7, accuracy: 8)
        XCTAssertEqual(reading.duration, 20, accuracy: 0.2)

        let series = reading.series(rules: rules)
        let pedal = try XCTUnwrap(series.first { $0.field.name == "accel_pedal" })
        let rpm = try XCTUnwrap(series.first { $0.field.name == "rpm" })
        // The pedal is down from 8.3 s to 16.8 s, and the engine speed is fresh in every row.
        let down = pedal.points.filter { PedalRange.standard.travel(at: $0.value) >= 85 }
        XCTAssertEqual(down.first?.elapsed ?? 0, 8.3, accuracy: 0.3)
        XCTAssertEqual(down.last?.elapsed ?? 0, 16.8, accuracy: 0.3)
        XCTAssertGreaterThan(rpm.points.map(\.value).max() ?? 0, 5300)
        XCTAssertEqual(rpm.points.count, reading.rows.count)

        // The barometer comes from the captured pass, so boost can be worked out.
        XCTAssertNotNil(series.first { $0.field.name == StandardFields.barometer.name })
    }

    func testAHotDayMakesLessBoostFromWarmerAirWithLessTiming() {
        let cool = DemoDrive.values(at: 16.7)
        let hot = DemoDrive.values(at: 16.7, tune: .hotDay)
        XCTAssertGreaterThan(hot["iat"] ?? 0, (cool["iat"] ?? 0) + 10)
        XCTAssertLessThan(hot["maf"] ?? 0, cool["maf"] ?? 0)
        XCTAssertEqual((cool["advance"] ?? 0) - (hot["advance"] ?? 0), 2, accuracy: 0.001)
        // Engine and road speed are the same drive.
        XCTAssertEqual(hot["rpm"], cool["rpm"])
        XCTAssertEqual(hot["speed"], cool["speed"])
    }
}
