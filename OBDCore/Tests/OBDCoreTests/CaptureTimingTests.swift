import XCTest
@testable import OBDCore

final class CaptureTimingTests: XCTestCase {

    func testReadsAreGatheredByTheHalfMinute() {
        var log = CaptureTimingLog()
        // Twelve reads a second for forty seconds: 70 ms from the adapter, 10 ms paused.
        var t = 0.0
        while t < 40 {
            log.note(asked: t, until: t + 1.0 / 12, adapter: 0.07, paused: 0.01, inFront: t < 20)
            t += 1.0 / 12
        }
        XCTAssertEqual(log.stretches.count, 2)
        let first = log.stretches[0]
        XCTAssertEqual(first.from, 0)
        XCTAssertEqual(first.reads, 360, accuracy: 1)
        XCTAssertEqual(first.seconds, 30, accuracy: 0.1)
        XCTAssertEqual(first.adapter, 25.2, accuracy: 0.2)
        XCTAssertEqual(first.paused, 3.6, accuracy: 0.1)
        XCTAssertEqual(first.app, 1.2, accuracy: 0.3)
        XCTAssertEqual(first.slow, 0)
        XCTAssertEqual(first.front, 240, accuracy: 1)

        let last = log.stretches[1]
        XCTAssertEqual(last.from, 30)
        XCTAssertEqual(last.seconds, 10, accuracy: 0.1)
        XCTAssertEqual(last.front, 0)
    }

    func testASlowAdapterAndASlowAppAreToldApart() {
        var adapterSlow = CaptureTimingLog()
        var appSlow = CaptureTimingLog()
        var t = 0.0
        while t < 30 {
            // Either way a read every 0.3 s: the adapter taking it all, or the app.
            adapterSlow.note(asked: t, until: t + 0.3, adapter: 0.29, paused: 0, inFront: true)
            appSlow.note(asked: t, until: t + 0.3, adapter: 0.07, paused: 0, inFront: true)
            t += 0.3
        }
        XCTAssertGreaterThan(adapterSlow.stretches[0].adapter, 28)
        XCTAssertLessThan(adapterSlow.stretches[0].app, 2)
        XCTAssertEqual(adapterSlow.stretches[0].slow, adapterSlow.stretches[0].reads)

        XCTAssertLessThan(appSlow.stretches[0].adapter, 8)
        XCTAssertGreaterThan(appSlow.stretches[0].app, 22)
        XCTAssertEqual(appSlow.stretches[0].slow, 0)
    }

    func testTheSidecarCarriesTheTimingAndOldOnesReadWithoutIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("timing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let polls = [Poll(key: "2101")!, Poll(key: "2103")!]

        let writer = try CaptureWriter(directory: directory, name: "timed", polls: polls,
                                       listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "test")
        var log = CaptureTimingLog()
        log.note(asked: 0.1, until: 0.2, adapter: 0.08, paused: 0, inFront: true)
        writer.timing = log.stretches
        try writer.finish()
        let meta = try CaptureMeta(data: Data(contentsOf: writer.sidecarURL))
        XCTAssertEqual(meta.timing, log.stretches)
        XCTAssertEqual(meta.timing?.first?.reads, 1)

        let plain = try CaptureWriter(directory: directory, name: "plain", polls: polls,
                                      listName: "", tx: 0x7E0, rx: 0x7E8, madeBy: "test")
        try plain.finish()
        let text = try String(contentsOf: plain.sidecarURL, encoding: .utf8)
        XCTAssertFalse(text.contains("timing"))
        XCTAssertNil(try CaptureMeta(data: Data(contentsOf: plain.sidecarURL)).timing)
    }

    func testAReadReportsHowLongTheSessionTook() async throws {
        let session = ELM327Session(transport: DemoAdapter.makeTransport())
        try await session.start()
        let result = await session.readBlocks([Poll(key: "2101")!])
        XCTAssertNotNil(result.blocks["2101"])
        XCTAssertGreaterThanOrEqual(result.seconds, 0)
        XCTAssertLessThan(result.seconds, 3)
    }
}
