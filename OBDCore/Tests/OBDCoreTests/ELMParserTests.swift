import XCTest
@testable import OBDCore

final class ELMParserTests: XCTestCase {

    /// The reply to `21 01` from the captured pass, as the adapter prints it (headers on,
    /// spaces off). Built independently of `ELMFormatter`.
    let block2101Lines = [
        "7E8101C6101BA002F0B",
        "7E8215446517C3D9B44",
        "7E822054E0A398E2851",
        "7E8233737023804EF33",
        "7E824BA000000000000",
    ]
    let block2101Data = "01ba002f0b5446517c3d9b44054e0a398e28513737023804ef33ba"

    func testLinesAreSplitAndTrimmed() {
        let raw = "ATZ\r\r\rELM327 v1.4\r\n\0 OK \r"
        XCTAssertEqual(ELMParser.lines(raw), ["ATZ", "ELM327 v1.4", "OK"])
    }

    func testFrameParsesWithAndWithoutSpaces() {
        let expected = CANFrame(id: 0x7E8, data: [0x06, 0x61, 0x82, 0x5F, 0xA0, 0x64, 0x00, 0x00])
        XCTAssertEqual(ELMParser.frame(fromLine: "7E80661825FA0640000"), expected)
        XCTAssertEqual(ELMParser.frame(fromLine: "7E8 06 61 82 5F A0 64 00 00"), expected)
    }

    func testStatusTextIsNotAFrame() {
        for line in ["NO DATA", "OK", "ELM327 v1.4", "SEARCHING...", "13.2V", "?", "7E", "7E8061"] {
            XCTAssertNil(ELMParser.frame(fromLine: line), line)
        }
    }

    func testSingleFrameReply() throws {
        let frames = ["7E80661825FA0640000"].compactMap { ELMParser.frame(fromLine: $0) }
        let messages = try ELMParser.messages(from: frames, responder: 0x7E8)
        XCTAssertEqual(messages, [[0x61, 0x82, 0x5F, 0xA0, 0x64, 0x00]])
        XCTAssertEqual(try ELMParser.reply(to: [0x21, 0x82], in: messages), [0x82, 0x5F, 0xA0, 0x64, 0x00])
    }

    func testMultiFrameReplyIsReassembled() throws {
        let frames = block2101Lines.compactMap { ELMParser.frame(fromLine: $0) }
        XCTAssertEqual(frames.count, 5)
        let messages = try ELMParser.messages(from: frames, responder: 0x7E8)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].count, 28)
        let data = try ELMParser.reply(to: [0x21, 0x01], in: messages)
        XCTAssertEqual(data, DemoAdapter.bytes(fromHex: block2101Data))
    }

    func testSpacedOutputReassemblesTheSame() throws {
        let spaced = [
            "7E8 10 1C 61 01 BA 00 2F 0B",
            "7E8 21 54 46 51 7C 3D 9B 44",
            "7E8 22 05 4E 0A 39 8E 28 51",
            "7E8 23 37 37 02 38 04 EF 33",
            "7E8 24 BA 00 00 00 00 00 00",
        ]
        let frames = spaced.compactMap { ELMParser.frame(fromLine: $0) }
        let messages = try ELMParser.messages(from: frames, responder: 0x7E8)
        let data = try ELMParser.reply(to: [0x21, 0x01], in: messages)
        XCTAssertEqual(data, DemoAdapter.bytes(fromHex: block2101Data))
    }

    func testFormatterMatchesTheCapturedLines() throws {
        let data = try XCTUnwrap(DemoAdapter.bytes(fromHex: block2101Data))
        XCTAssertEqual(ELMFormatter.lines(for: [0x61] + data, id: 0x7E8), block2101Lines)
    }

    func testEveryCapturedBlockSurvivesTheRoundTrip() throws {
        for (key, hex) in DemoAdapter.capturedBlocks {
            let poll = try XCTUnwrap(Poll(key: key), key)
            let data = try XCTUnwrap(DemoAdapter.bytes(fromHex: hex), key)
            let lines = ELMFormatter.lines(for: [poll.service + 0x40] + data, id: 0x7E8)
            let frames = lines.compactMap { ELMParser.frame(fromLine: $0) }
            let messages = try ELMParser.messages(from: frames, responder: 0x7E8)
            XCTAssertEqual(try ELMParser.reply(to: poll.request, in: messages), data, key)
        }
    }

    func testFramesFromOtherIdsAreIgnored() throws {
        let lines = ["7E90341000000000000", "7E80661825FA0640000"]
        let frames = lines.compactMap { ELMParser.frame(fromLine: $0) }
        let messages = try ELMParser.messages(from: frames, responder: 0x7E8)
        XCTAssertEqual(messages.count, 1)
    }

    func testIncompleteReplyIsAnError() {
        let frames = Array(block2101Lines.prefix(3)).compactMap { ELMParser.frame(fromLine: $0) }
        XCTAssertThrowsError(try ELMParser.messages(from: frames, responder: 0x7E8))
    }

    func testOutOfSequenceFrameIsAnError() {
        let lines = [block2101Lines[0], block2101Lines[2]]
        let frames = lines.compactMap { ELMParser.frame(fromLine: $0) }
        XCTAssertThrowsError(try ELMParser.messages(from: frames, responder: 0x7E8))
    }

    func testNegativeResponseIsReported() {
        let messages: [[UInt8]] = [[0x7F, 0x21, 0x12]]
        XCTAssertThrowsError(try ELMParser.reply(to: [0x21, 0x99], in: messages)) { error in
            XCTAssertEqual(error as? OBDError, .negativeResponse(service: 0x21, code: 0x12))
        }
    }

    func testResponsePendingWithoutAFinalAnswer() {
        let messages: [[UInt8]] = [[0x7F, 0x21, 0x78]]
        XCTAssertThrowsError(try ELMParser.reply(to: [0x21, 0x01], in: messages)) { error in
            XCTAssertEqual(error as? OBDError, .responsePending)
        }
    }

    func testResponsePendingThenTheAnswer() throws {
        let messages: [[UInt8]] = [[0x7F, 0x21, 0x78], [0x61, 0x01, 0xAA]]
        XCTAssertEqual(try ELMParser.reply(to: [0x21, 0x01], in: messages), [0x01, 0xAA])
    }

    func testALateReplyToAnotherBlockIsSkipped() throws {
        let messages: [[UInt8]] = [[0x61, 0x03, 0x11], [0x61, 0x01, 0xAA]]
        XCTAssertEqual(try ELMParser.reply(to: [0x21, 0x01], in: messages), [0x01, 0xAA])
    }

    func testOnlyAStaleReplyMeansNoReply() {
        let messages: [[UInt8]] = [[0x61, 0x03, 0x11]]
        XCTAssertThrowsError(try ELMParser.reply(to: [0x21, 0x01], in: messages)) { error in
            XCTAssertEqual(error as? OBDError, .noReply)
        }
    }

    func testARefusalOfAnotherServiceIsNotOurs() {
        let messages: [[UInt8]] = [[0x7F, 0x01, 0x12]]
        XCTAssertThrowsError(try ELMParser.reply(to: [0x21, 0x01], in: messages)) { error in
            XCTAssertEqual(error as? OBDError, .noReply)
        }
    }

    func testAdapterStatusTexts() {
        XCTAssertNil(ELMParser.adapterError(in: ["7E80661825FA0640000"]))
        XCTAssertNil(ELMParser.adapterError(in: ["OK"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["NO DATA"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["CAN ERROR"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["UNABLE TO CONNECT"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["7E8 06 41 0C <DATA ERROR"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["?"]))
        XCTAssertNotNil(ELMParser.adapterError(in: ["ERR94"]))
    }
}
