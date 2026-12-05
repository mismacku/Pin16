import XCTest
@testable import OBDCore

/// A clock the tests move by hand.
private final class HandClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval = 1000

    var now: TimeInterval {
        lock.withLock { seconds }
    }

    func advance(_ by: TimeInterval) {
        lock.withLock { seconds += by }
    }
}

final class ReplayTransportTests: XCTestCase {

    /// Three rows: engine speed rises, and the barometer is missing from the middle one.
    private let capture = """
        time,elapsed_s,2101,0133,2125
        t0,0.000,01aa0001,3351,ERR
        t1,1.000,01bb0002,ERR,2500000018000000
        t2,3.000,01cc0003,3350,

        """

    private func reading() throws -> CaptureReading {
        try CaptureReading(csv: capture)
    }

    // MARK: The clock

    func testTheClockRunsAtItsRatePausesSeeksAndStopsAtTheEnd() {
        let hand = HandClock()
        let clock = ReplayClock(duration: 10, now: { hand.now })
        XCTAssertEqual(clock.position, 0)
        hand.advance(2)
        XCTAssertEqual(clock.position, 2, accuracy: 1e-9)

        clock.rate = 0
        hand.advance(5)
        XCTAssertEqual(clock.position, 2, accuracy: 1e-9)

        clock.rate = 2
        hand.advance(1.5)
        XCTAssertEqual(clock.position, 5, accuracy: 1e-9)

        clock.seek(to: 1)
        XCTAssertEqual(clock.position, 1, accuracy: 1e-9)
        XCTAssertEqual(clock.rate, 2)
        hand.advance(4)
        XCTAssertEqual(clock.position, 9, accuracy: 1e-9)
        XCTAssertFalse(clock.isAtEnd)

        hand.advance(100)
        XCTAssertEqual(clock.position, 10)
        XCTAssertTrue(clock.isAtEnd)

        clock.seek(to: -5)
        XCTAssertEqual(clock.position, 0)
        clock.seek(to: 50)
        XCTAssertEqual(clock.position, 10)
        clock.seek(to: .nan)
        XCTAssertEqual(clock.position, 0)
        clock.rate = -1
        XCTAssertEqual(clock.rate, 0)
    }

    func testTheClockIsSafeFromManyThreads() {
        let clock = ReplayClock(duration: 60)
        DispatchQueue.concurrentPerform(iterations: 2000) { index in
            switch index % 3 {
            case 0: clock.seek(to: Double(index % 60))
            case 1: clock.rate = Double(index % 4)
            default: XCTAssertLessThanOrEqual(clock.position, 60)
            }
        }
    }

    // MARK: The transport

    func testRepliesAreTheRecordedRowAtThePosition() throws {
        let reading = try reading()
        XCTAssertEqual(ReplayTransport.respond(to: "2101", capture: reading, at: 0),
                       DemoAdapter.frames([0x61, 0x01, 0xAA, 0x00, 0x01]))
        XCTAssertEqual(ReplayTransport.respond(to: "0133", capture: reading, at: 0.5),
                       DemoAdapter.frames([0x41, 0x33, 0x51]))
        // ERR, empty, not recorded at all: NO DATA.
        XCTAssertEqual(ReplayTransport.respond(to: "0133", capture: reading, at: 1.5), "NO DATA")
        XCTAssertEqual(ReplayTransport.respond(to: "2125", capture: reading, at: 3), "NO DATA")
        XCTAssertEqual(ReplayTransport.respond(to: "2103", capture: reading, at: 0), "NO DATA")
        XCTAssertEqual(ReplayTransport.respond(to: "03", capture: reading, at: 0), "NO DATA")
        XCTAssertEqual(ReplayTransport.respond(to: "0902", capture: reading, at: 0), "NO DATA")
        // The adapter's own commands are answered as the demo adapter answers them.
        for command in ["ATZ", "ATE0", "ATSP6", "ATSH7E0", "ATRV"] {
            XCTAssertEqual(ReplayTransport.respond(to: command, capture: reading, at: 0),
                           DemoAdapter.respond(to: command))
        }
    }

    func testASessionReadsTheRecordingAsThePositionMoves() async throws {
        let hand = HandClock()
        let clock = ReplayClock(duration: try reading().duration, now: { hand.now })
        let transport = ReplayTransport.make(try reading(), clock: clock)
        let session = ELM327Session(transport: transport)
        try await session.start()
        XCTAssertEqual(transport.sent, ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP6", "ATSH7E0", "ATCRA7E8"])

        let polls = ["2101", "0133", "2125"].compactMap { Poll(key: $0) }
        clock.seek(to: 0)
        var result = await session.readBlocks(polls)
        XCTAssertEqual(result.blocks, ["2101": [0x01, 0xAA, 0x00, 0x01], "0133": [0x33, 0x51]])
        XCTAssertNotNil(result.errors["2125"])

        hand.advance(1.2)
        result = await session.readBlocks(polls)
        XCTAssertEqual(result.blocks, ["2101": [0x01, 0xBB, 0x00, 0x02], "2125": [0x25, 0x00, 0x00, 0x00, 0x18, 0x00, 0x00, 0x00]])
        XCTAssertNotNil(result.errors["0133"])

        // Faster, and past the end: the last row stays.
        clock.rate = 4
        hand.advance(10)
        result = await session.readBlocks(polls)
        XCTAssertEqual(result.blocks["2101"], [0x01, 0xCC, 0x00, 0x03])
        XCTAssertEqual(result.blocks["0133"], [0x33, 0x50])
        XCTAssertTrue(clock.isAtEnd)

        // Back to the start.
        clock.seek(to: 0)
        result = await session.readBlocks(polls)
        XCTAssertEqual(result.blocks["2101"], [0x01, 0xAA, 0x00, 0x01])

        await session.stop()
    }

    func testCodesAndTheVINGetHarmlessAnswersAndTheLockStillHolds() async throws {
        let reading = try reading()
        let transport = ReplayTransport.make(reading, clock: ReplayClock(duration: reading.duration))
        let session = ELM327Session(transport: transport)
        try await session.start()

        for service: UInt8 in [0x03, 0x07, 0x0A] {
            do {
                _ = try await session.readCodes(service: service)
                XCTFail("a recording has no fault codes to give")
            } catch OBDError.adapter {
                // NO DATA
            }
        }
        await XCTAssertThrowsErrorAsync(try await session.readVIN())
        await XCTAssertThrowsErrorAsync(try await session.readCalibrationIDs())
        let identity = try await session.adapterIdentity()
        XCTAssertFalse(identity.isEmpty)

        // A request off the read-only list is refused before the replay sees it.
        let before = transport.sent
        do {
            _ = try await session.request([0x04])
            XCTFail("04 was sent")
        } catch OBDError.notReadOnly {
            // refused
        }
        XCTAssertEqual(transport.sent, before)
        for line in transport.sent where !line.hasPrefix("AT") {
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: DemoAdapter.bytes(fromHex: line) ?? []))
        }
        await session.stop()
    }
}

private func XCTAssertThrowsErrorAsync<T>(
    _ body: @autoclosure () async throws -> T,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await body()
        XCTFail("no error was thrown", file: file, line: line)
    } catch {
        // thrown, as expected
    }
}
