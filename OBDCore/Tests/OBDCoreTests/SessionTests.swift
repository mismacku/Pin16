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
        XCTAssertEqual(result.blocks.count, 9)

        let values = rules.decode(result.blocks)
        XCTAssertEqual(values.count, 30)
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

        let stored = try await session.readCodes(service: 0x03)
        XCTAssertEqual(stored, [])
        let vin = try await session.readVIN()
        XCTAssertEqual(vin, DemoAdapter.demoVIN)
        let calibrations = try await session.readCalibrationIDs()
        XCTAssertEqual(calibrations, ["DEMO-CAL-0001"])
        let voltage = try await session.adapterVoltage()
        XCTAssertEqual(voltage, 13.2)
        await session.stop()
    }

    func testThereIsNoWayToClearCodes() async throws {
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
