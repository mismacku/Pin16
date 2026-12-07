import XCTest
@testable import OBDCore

final class DecodeRulesTests: XCTestCase {

    /// What the owner's own logging tool decoded for the captured pass. The nine optional
    /// fields were not in that log; their values come from the same arithmetic applied to
    /// the same blocks.
    let expected: [String: Double] = [
        "maf": 29,
        "iat": 30,
        "coolant": 84,
        "rpm": 3942.75,
        "runtime": 1358,
        "throttle_rel": 3.9215686274509802,
        "throttle": 22.352941176470587,
        "throttle_e": 55.68627450980392,
        "accel_pedal": 15.686274509803921,
        "accel_pedal_g": 31.764705882352942,
        "load": 72.94117647058823,
        "battery": 13.242,
        "trim_b1": -10.9375,
        "trim_b2": -11.71875,
        "advance": 27,
        "o2_voltage": 0.955,
        "cat_temp_1": 571,
        "cat_temp_2": 571,
        "iat_dup": 30,
        "speed": 68,
        "gear_bits": 24,
        "four_wheel_drive": 0,
        "low_range": 0,
        "short_trim_b1": 0,
        "short_trim_b2": 0,
        "gear_commanded": 4,
        "lockup": 0,
        "atf_temp": 60,
        "cam_target_b1": 1.875,
        "cam_advance_b1": 0.634765625,
        "cam_target_b2": 1.875,
        "cam_advance_b2": 2.59765625,
    ]

    func capturedBlocks() throws -> [String: [UInt8]] {
        var blocks: [String: [UInt8]] = [:]
        for (key, hex) in DemoAdapter.capturedBlocks {
            blocks[key] = try XCTUnwrap(DemoAdapter.bytes(fromHex: hex), key)
        }
        return blocks
    }

    /// The fields of the misfire block (`21 45`) and the knock block (`21 37`), which the
    /// captured pass did not read. The owner said to add them on 2026-12-07.
    let misfireAndKnock = [
        "misfire_cyl1", "misfire_cyl2", "misfire_cyl3", "misfire_cyl4", "misfire_cyl5", "misfire_cyl6",
        "misfire_total", "misfire_firings", "knock_learned", "knock_feedback", "fuel_cut",
    ]

    func testBundledRulesLoad() throws {
        let rules = try Rules.bundled()
        XCTAssertEqual(rules.fields.count, 43)
        XCTAssertEqual(
            rules.polls.map { $0.key },
            ["2101", "2103", "2104", "2105", "2151", "2125", "2185", "2182", "21AD", "2145", "2137"]
        )
        XCTAssertEqual(Set(rules.fields.map { $0.name }), Set(expected.keys).union(misfireAndKnock))
    }

    func testTheMisfireBlockReadsEachCylinderAndTheTotal() throws {
        let rules = try Rules.bundled()
        // Made up, in the truck's layout, with a different count on each cylinder so a
        // byte read for the wrong cylinder shows: cylinders 1 to 6 have 1 to 6, the total
        // 21, and the window's firing count is 0x0190 = 400.
        let reply: [UInt8] = [0x45, 0x01, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x15, 0x01, 0x90, 0xA5, 0x00, 0x80]
        let values = rules.decode(["2145": reply])
        for cylinder in 1...6 {
            XCTAssertEqual(values["misfire_cyl\(cylinder)"], Double(cylinder), "cylinder \(cylinder)")
        }
        XCTAssertEqual(values["misfire_total"], 21)
        XCTAssertEqual(values["misfire_firings"], 400)
        XCTAssertEqual(values.count, 8)
    }

    func testTheKnockBlockReadsTheLearnedValueTheFeedbackAndTheFuelCut() throws {
        let rules = try Rules.bundled()
        // Made up: learned 0x82F0 is 23.5 degrees; feedback 0x7F00 is 8 degrees of retard;
        // byte 18 0xC6 has the decel fuel cut bit (0x02) set.
        var reply = [UInt8](repeating: 0, count: 19)
        reply[0] = 0x37
        reply[5] = 0x82; reply[6] = 0xF0
        reply[7] = 0x7F; reply[8] = 0x00
        reply[18] = 0xC6
        var values = rules.decode(["2137": reply])
        XCTAssertEqual(try XCTUnwrap(values["knock_learned"]), 23.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values["knock_feedback"]), -8, accuracy: 1e-9)
        XCTAssertEqual(values["fuel_cut"], 1)

        // No retard reads 0. With the any-cut bit (0x40) set and the decel bit clear, the
        // flag reads 0: only a deceleration cut sets it.
        reply[7] = 0x80; reply[8] = 0x00
        reply[18] = 0xC4
        values = rules.decode(["2137": reply])
        XCTAssertEqual(try XCTUnwrap(values["knock_feedback"]), 0, accuracy: 1e-9)
        XCTAssertEqual(values["fuel_cut"], 0)
        XCTAssertEqual(values.count, 3)
    }

    func testTheDemoAnswersTheMisfireAndKnockBlocks() throws {
        let rules = try Rules.bundled()
        var blocks: [String: [UInt8]] = [:]
        for (key, hex) in DemoAdapter.madeUpBlocks {
            blocks[key] = try XCTUnwrap(DemoAdapter.bytes(fromHex: hex), key)
        }
        XCTAssertEqual(blocks["2137"]?.count, 19)
        let values = rules.decode(blocks)
        XCTAssertEqual(Set(values.keys), Set(misfireAndKnock))
        XCTAssertEqual(try XCTUnwrap(values["knock_learned"]), 21, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values["knock_feedback"]), 0, accuracy: 1e-9)
        XCTAssertEqual(values["fuel_cut"], 0)
        XCTAssertEqual(values["misfire_total"], 0)
        XCTAssertEqual(values["misfire_firings"], 288)
    }

    func testAFlagIsOneBitOfAByteItSharesWithOthers() throws {
        let flag = Field(name: "flag", poll: "2125", byteOffset: 6, width: 1, unit: "flag", mask: 0x20)
        // Set or not, whatever the byte's other bits are doing.
        XCTAssertEqual(flag.extract([0x25, 0, 0, 0, 0, 0, 0x20, 0]), 1)
        XCTAssertEqual(flag.extract([0x25, 0, 0, 0, 0, 0, 0x2C, 0]), 1)
        XCTAssertEqual(flag.extract([0x25, 0, 0, 0, 0, 0, 0xFF, 0]), 1)
        XCTAssertEqual(flag.extract([0x25, 0, 0, 0, 0, 0, 0x00, 0]), 0)
        XCTAssertEqual(flag.extract([0x25, 0, 0, 0, 0, 0, 0xDF, 0]), 0)
        // A reply too short to hold the byte gives nothing, as for any field.
        XCTAssertNil(flag.extract([0x25, 0, 0]))
        // Without a mask the same field is the whole byte, as it always was.
        let whole = Field(name: "whole", poll: "2125", byteOffset: 6, width: 1)
        XCTAssertEqual(whole.extract([0x25, 0, 0, 0, 0, 0, 0x2C, 0]), 44)
    }

    func testTheRulesFileNamesFourWheelDriveAndLowRangeByMask() throws {
        let rules = try Rules.bundled()
        let fourWheel = try XCTUnwrap(rules.fields.first { $0.name == "four_wheel_drive" })
        let low = try XCTUnwrap(rules.fields.first { $0.name == "low_range" })
        XCTAssertEqual([fourWheel.poll, low.poll], ["2125", "2125"])
        XCTAssertEqual([fourWheel.byteOffset, low.byteOffset], [6, 6])
        XCTAssertEqual([fourWheel.mask, low.mask], [0x20, 0x08])

        func mode(_ byte: UInt8) -> DriveMode? {
            DriveMode(values: rules.decode(["2125": [0x25, 0, 0, 0, 0x10, 0, byte, 0]]))
        }
        XCTAssertEqual(mode(0x00), .twoWheel)
        XCTAssertEqual(mode(0x04), .twoWheel)
        XCTAssertEqual(mode(0x20), .fourHigh)
        XCTAssertEqual(mode(0x24), .fourHigh)
        XCTAssertEqual(mode(0x28), .fourLow)
        XCTAssertEqual(mode(0x2C), .fourLow)
        XCTAssertEqual(mode(0x28)?.label, "4L")
        // Neither flag read: nothing is claimed.
        XCTAssertNil(DriveMode(values: ["rpm": 800]))
    }

    func testAFlagWrittenIntoAReplyLeavesTheOtherBitsAlone() throws {
        let flag = Field(name: "flag", poll: "2125", byteOffset: 6, width: 1, unit: "flag", mask: 0x08)
        var reply: [UInt8] = [0x25, 0, 0, 0, 0, 0, 0x24, 0]
        flag.put(1, into: &reply)
        XCTAssertEqual(reply[6], 0x2C)
        flag.put(0, into: &reply)
        XCTAssertEqual(reply[6], 0x24)
    }

    func testEveryPollInTheRulesIsOnTheReadOnlyList() throws {
        for poll in try Rules.bundled().polls {
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: poll.request), poll.key)
        }
    }

    func testCapturedPassDecodesToTheLoggedValues() throws {
        let rules = try Rules.bundled()
        let values = rules.decode(try capturedBlocks())
        XCTAssertEqual(values.count, expected.count)
        for (name, want) in expected {
            let got = try XCTUnwrap(values[name], name)
            XCTAssertEqual(got, want, accuracy: 1e-9, name)
        }
    }

    func testAMissingBlockLeavesItsFieldsOut() throws {
        let rules = try Rules.bundled()
        var blocks = try capturedBlocks()
        blocks["2182"] = nil
        let values = rules.decode(blocks)
        XCTAssertNil(values["atf_temp"])
        XCTAssertNotNil(values["rpm"])
    }

    func testAShortReplyDecodesToNothing() {
        let field = Field(name: "x", poll: "2101", byteOffset: 9, width: 2, bigEndian: true, scale: 0.25)
        XCTAssertNil(field.extract([0x01, 0x02, 0x03]))
        XCTAssertNil(field.extract([UInt8](repeating: 0, count: 10)))
        XCTAssertNotNil(field.extract([UInt8](repeating: 0, count: 11)))
    }

    func testSignedFieldsAreTwosComplement() throws {
        let field = Field(name: "cam", poll: "21AD", byteOffset: 1, width: 2, bigEndian: true,
                          scale: 0.009765625, isSigned: true)
        XCTAssertEqual(try XCTUnwrap(field.extract([0xAD, 0xFF, 0x9A])), -0.99609375, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(field.extract([0xAD, 0x00, 0x66])), 0.99609375, accuracy: 1e-12)

        let byte = Field(name: "b", poll: "2101", byteOffset: 0, width: 1, isSigned: true)
        XCTAssertEqual(byte.extract([0x80]), -128)
        XCTAssertEqual(byte.extract([0x7F]), 127)
    }

    func testByteOrderAndDefaults() {
        let little = Field(name: "le", poll: "2101", byteOffset: 0, width: 2)
        XCTAssertEqual(little.extract([0x34, 0x12]), 4660)
        let big = Field(name: "be", poll: "2101", byteOffset: 0, width: 2, bigEndian: true)
        XCTAssertEqual(big.extract([0x34, 0x12]), 13330)
        // A zero or missing scale means 1, and a missing width means one byte.
        let bare = Field(name: "bare", poll: "2101", byteOffset: 1, scale: 0)
        XCTAssertEqual(bare.extract([0x00, 0x2A]), 42)
    }

    func testPollKeys() {
        XCTAssertEqual(Poll(key: "21:c1"), Poll(service: 0x21, id: 0xC1))
        XCTAssertEqual(Poll(key: "0621")?.key, "0621")
        XCTAssertEqual(Poll(key: "21AD")?.request, [0x21, 0xAD])
        XCTAssertNil(Poll(key: "21"))
        XCTAssertNil(Poll(key: "21ZZ"))
    }

    func testImperialDisplay() {
        XCTAssertEqual(ImperialUnits.convert(60, unit: "C"), DisplayValue(value: 140, unit: "°F"))
        XCTAssertEqual(ImperialUnits.convert(-40, unit: "C").value, -40, accuracy: 1e-9)
        XCTAssertEqual(ImperialUnits.convert(68, unit: "km/h").value, 42.253241056, accuracy: 1e-6)
        XCTAssertEqual(ImperialUnits.convert(68, unit: "km/h").unit, "mph")
        XCTAssertEqual(ImperialUnits.convert(29, unit: "g/s").value, 3.836043353, accuracy: 1e-6)
        XCTAssertEqual(ImperialUnits.convert(29, unit: "g/s").unit, "lb/min")
        XCTAssertEqual(ImperialUnits.convert(13.2, unit: "V"), DisplayValue(value: 13.2, unit: "V"))
        XCTAssertEqual(ImperialUnits.convert(5, unit: nil).unit, "")
    }

    func testShiftRangeLabels() {
        XCTAssertEqual(ShiftRange.label(bits: 0x80), "P")
        XCTAssertEqual(ShiftRange.label(bits: 0x40), "R")
        XCTAssertEqual(ShiftRange.label(bits: 0x20), "N")
        XCTAssertEqual(ShiftRange.label(bits: 0x10), "D")
        XCTAssertEqual(ShiftRange.label(bits: 0x00), "0x0")
    }

    /// The lever positions below D, as the truck reported them on 2026-12-05.
    func testShiftRangeLabelsBelowDrive() {
        // The session's log: 2506000010000000 in D, 2506000018000000 in 4.
        XCTAssertEqual(ShiftRange.label(bits: 0x18), "4")
        XCTAssertEqual(ShiftRange.label(bits: 0x04), "3")
        XCTAssertEqual(ShiftRange.label(bits: 0x02), "2")
        XCTAssertEqual(ShiftRange.label(bits: 0x03), "L")
        // Values nobody has seen stay raw.
        XCTAssertEqual(ShiftRange.label(bits: 0x01), "0x1")
        XCTAssertEqual(ShiftRange.label(bits: 0x08), "0x8")
        XCTAssertEqual(ShiftRange.label(bits: 0x06), "0x6")
    }

    func testFaultCodes() {
        XCTAssertEqual(DTCDecoder.code(0x01, 0x71), "P0171")
        XCTAssertEqual(DTCDecoder.code(0x42, 0x10), "C0210")
        XCTAssertEqual(DTCDecoder.code(0x91, 0x23), "B1123")
        XCTAssertEqual(DTCDecoder.code(0xC1, 0x00), "U0100")
        XCTAssertEqual(DTCDecoder.decode(canReply: [0x02, 0x01, 0x71, 0x03, 0x00]).map { $0.code }, ["P0171", "P0300"])
        XCTAssertEqual(DTCDecoder.decode(canReply: [0x00]), [])
        XCTAssertEqual(DTCDecoder.decode(canReply: []), [])
        // Padding after the last code is not a code.
        XCTAssertEqual(DTCDecoder.decode(canReply: [0x01, 0x04, 0x20, 0x00, 0x00]).map { $0.code }, ["P0420"])
    }
}
