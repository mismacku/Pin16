import XCTest
@testable import OBDCore

/// A link that accepts everything and never answers.
final class SilentTransport: OBDTransport, @unchecked Sendable {
    let incoming: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation

    init() {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
        self.incoming = stream
        self.continuation = continuation
    }

    func connect() async throws {}
    func write(_ data: Data) async throws {}
    func disconnect() { continuation.finish() }
}

final class SessionTests: XCTestCase {

    func testStartSetsTheAdapterUpForTheTruck() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        XCTAssertEqual(
            transport.sent,
            ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP6", "ATSH7E0", "ATCRA7E8"]
        )
        await session.stop()
    }

    func testOnePassReadsAndDecodesEveryField() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        let rules = try Rules.bundled()
        let result = await session.readBlocks(rules.polls)
        XCTAssertEqual(result.errors, [:])
        XCTAssertEqual(result.blocks.count, 11)

        let values = rules.decode(result.blocks)
        XCTAssertEqual(values.count, 43)
        XCTAssertEqual(try XCTUnwrap(values["rpm"]), 3942.75, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values["speed"]), 68, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values["atf_temp"]), 60, accuracy: 1e-9)
        await session.stop()
    }

    func testARefusedRequestNeverReachesTheAdapter() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()
        let sentBefore = transport.sent

        let refused: [[UInt8]] = [
            [0x04], [0x14, 0xFF, 0x00], [0x10, 0x02], [0x27, 0x01], [0x2E, 0xF1, 0x90, 0x00],
            [0x31, 0x01, 0xFF, 0x00], [0x34, 0x00], [0x36, 0x01], [0x3B, 0x01, 0x00],
            [0x21, 0x01, 0x00], [],
        ]
        for request in refused {
            do {
                _ = try await session.request(request)
                XCTFail("\(ReadOnlyPolicy.hex(request)) was sent")
            } catch OBDError.notReadOnly {
                // refused before anything was written
            } catch {
                XCTFail("wrong error for \(ReadOnlyPolicy.hex(request)): \(error)")
            }
        }

        for command in ["ATCAF0", "ATMA", "ATWM8100F13E", "ATZ\r04"] {
            do {
                try await session.adapter(command)
                XCTFail("\(command) was sent")
            } catch OBDError.notReadOnly {
                // refused
            } catch {
                XCTFail("wrong error for \(command): \(error)")
            }
        }

        XCTAssertEqual(transport.sent, sentBefore)
        await session.stop()
    }

    func testCodesVinAndCalibrationRead() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        // The demo has one misfire code stored, and nothing pending.
        let stored = try await session.readCodes(service: 0x03)
        XCTAssertEqual(stored, [DTC(code: "P0300")])
        let pending = try await session.readCodes(service: 0x07)
        XCTAssertEqual(pending, [])
        let vin = try await session.readVIN()
        XCTAssertEqual(vin, DemoAdapter.demoVIN)
        let calibrations = try await session.readCalibrationIDs()
        XCTAssertEqual(calibrations, ["DEMO-CAL-0001"])
        let voltage = try await session.adapterVoltage()
        XCTAssertEqual(voltage, 13.2)
        await session.stop()
    }

    func testReadingCodesCannotClearThem() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()
        let sentBefore = transport.sent

        do {
            _ = try await session.readCodes(service: 0x04)
            XCTFail("service 04 was sent")
        } catch OBDError.notReadOnly {
            // refused
        }
        XCTAssertEqual(transport.sent, sentBefore)
        await session.stop()
    }

    /// An adapter that answers the clear request with `reply`, and everything else as
    /// the demo adapter does.
    private func transport(answeringClearWith reply: String) -> ScriptedTransport {
        ScriptedTransport(respond: { $0 == "04" ? reply : DemoAdapter.respond(to: $0) })
    }

    func testClearingCodesSendsTheOneRequestAndNothingElse() async throws {
        let transport = transport(answeringClearWith: DemoAdapter.frames([0x44]))
        let session = ELM327Session(transport: transport)
        try await session.start()
        let sentBefore = transport.sent

        try await session.clearCodes()

        XCTAssertEqual(transport.sent, sentBefore + ["04"])
        await session.stop()
    }

    /// The demo adapter behaves as an ECU does after a clear: the stored code, the lamp
    /// and the freeze frame go, readiness starts over, the monitor tests report zeros,
    /// and the permanent code stays.
    func testTheDemoAdapterForgetsWhatAClearRemoves() async throws {
        let session = ELM327Session(transport: DemoAdapter.makeTransport())
        try await session.start()

        let storedBefore = try await session.readCodes(service: 0x03)
        XCTAssertEqual(storedBefore, [DTC(code: "P0300")])
        let frameBefore = try await session.readFreezeFrame()
        XCTAssertEqual(frameBefore.code, DTC(code: "P0300"))

        try await session.clearCodes()

        let stored = try await session.readCodes(service: 0x03)
        XCTAssertEqual(stored, [])
        let permanent = try await session.readCodes(service: 0x0A)
        XCTAssertEqual(permanent, [DTC(code: "P0300")])
        let frame = try await session.readFreezeFrame()
        XCTAssertNil(frame.code)

        let readiness = try await session.readReadiness()
        XCTAssertFalse(readiness.status.lampOn)
        XCTAssertEqual(readiness.status.storedCodeCount, 0)
        XCTAssertTrue(readiness.status.monitors.filter(\.supported).allSatisfy { !$0.complete })
        XCTAssertEqual(readiness.kilometresSinceCleared, 0)
        XCTAssertEqual(readiness.warmUpsSinceCleared, 0)

        let scan = try await session.readMonitors(progress: { _ in })
        XCTAssertFalse(scan.results.isEmpty)
        for test in scan.results.flatMap(\.tests) {
            XCTAssertEqual(test.rawValue, 0)
            XCTAssertEqual(test.rawMinimum, 0)
            XCTAssertEqual(test.rawMaximum, 0)
        }

        // Another adapter starts as the first did: nothing is shared between them.
        let other = ELM327Session(transport: DemoAdapter.makeTransport())
        try await other.start()
        let otherStored = try await other.readCodes(service: 0x03)
        XCTAssertEqual(otherStored, [DTC(code: "P0300")])

        await session.stop()
        await other.stop()
    }

    func testARefusalToClearIsReported() async throws {
        // 7F 04 22: conditions not correct, as with the engine running.
        let transport = transport(answeringClearWith: DemoAdapter.frames([0x7F, 0x04, 0x22]))
        let session = ELM327Session(transport: transport)
        try await session.start()

        do {
            try await session.clearCodes()
            XCTFail("a refusal was taken for a clear")
        } catch OBDError.negativeResponse(let service, let code) {
            XCTAssertEqual(service, 0x04)
            XCTAssertEqual(code, 0x22)
        }
        await session.stop()
    }

    func testAClearNobodyAnswersIsNotTakenForDone() async throws {
        let transport = transport(answeringClearWith: "NO DATA")
        let session = ELM327Session(transport: transport)
        try await session.start()

        do {
            try await session.clearCodes()
            XCTFail("silence was taken for a clear")
        } catch OBDError.adapter {
            // reported as the adapter put it
        }
        await session.stop()
    }

    /// The clear request still cannot be sent as a request, with or without extra bytes:
    /// `clearCodes()` is the only way, and it takes nothing from its caller.
    func testTheClearServiceIsStillRefusedAsARequest() async throws {
        let transport = transport(answeringClearWith: DemoAdapter.frames([0x44]))
        let session = ELM327Session(transport: transport)
        try await session.start()
        let sentBefore = transport.sent

        for request: [UInt8] in [[0x04], [0x04, 0x00], [0x04, 0xFF, 0x00]] {
            do {
                _ = try await session.request(request)
                XCTFail("\(ReadOnlyPolicy.hex(request)) was sent")
            } catch OBDError.notReadOnly {
                // refused before anything was written
            }
        }
        XCTAssertEqual(transport.sent, sentBefore)
        await session.stop()
    }

    func testAnUnknownBlockIsReportedAndThePassGoesOn() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        let result = await session.readBlocks([Poll(service: 0x21, id: 0x99), Poll(service: 0x21, id: 0x82)])
        XCTAssertNotNil(result.errors["2199"])
        XCTAssertEqual(result.blocks["2182"], [0x82, 0x5F, 0xA0, 0x64, 0x00])
        await session.stop()
    }

    func testASilentAdapterTimesOut() async {
        let session = ELM327Session(transport: SilentTransport())
        do {
            try await session.adapter("ATI", timeout: 0.2)
            XCTFail("no timeout")
        } catch {
            XCTAssertEqual(error as? OBDError, .timeout)
        }
    }

    func testCommandsRunOneAtATime() async throws {
        let transport = DemoAdapter.makeTransport()
        let session = ELM327Session(transport: transport)
        try await session.start()

        async let first = session.request([0x21, 0x01])
        async let second = session.request([0x21, 0x03])
        async let third = session.request([0x21, 0x82])
        let replies = try await [first, second, third]

        XCTAssertEqual(replies[0].first, 0x01)
        XCTAssertEqual(replies[1].first, 0x03)
        XCTAssertEqual(replies[2].first, 0x82)
        await session.stop()
    }
}
