import XCTest
@testable import OBDCore

final class ValueHistoryTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func at(_ seconds: Double) -> Date {
        start.addingTimeInterval(seconds)
    }

    private func values(_ samples: [ValueHistory.Sample]) -> [Double] {
        samples.map(\.value)
    }

    func testSamplesAreKeptInOrderPerValue() {
        var history = ValueHistory()
        history.record(["rpm": 800, "coolant": 20], at: at(0))
        history.record(["rpm": 900, "coolant": 21], at: at(1))
        history.record(1200, for: "rpm", at: at(2))

        XCTAssertEqual(values(history.samples(for: "rpm")), [800, 900, 1200])
        XCTAssertEqual(history.samples(for: "rpm").map(\.time), [at(0), at(1), at(2)])
        XCTAssertEqual(values(history.samples(for: "coolant")), [20, 21])
        XCTAssertEqual(history.latest(for: "rpm"), ValueHistory.Sample(time: at(2), value: 1200))
        XCTAssertEqual(history.samples(for: "speed"), [])
        XCTAssertNil(history.latest(for: "speed"))
    }

    func testValuesThatAreNotNumbersAreIgnored() {
        var history = ValueHistory()
        history.record(.nan, for: "rpm", at: at(0))
        history.record(.infinity, for: "rpm", at: at(1))
        XCTAssertEqual(history.samples(for: "rpm"), [])
        XCTAssertNil(history.minimum(for: "rpm"))
    }

    func testARunOfEqualValuesKeepsItsEnds() {
        var history = ValueHistory()
        history.record(5, for: "x", at: at(0))
        for second in 1...10 {
            history.record(7, for: "x", at: at(Double(second)))
        }
        history.record(6, for: "x", at: at(11))

        let samples = history.samples(for: "x")
        XCTAssertEqual(values(samples), [5, 7, 7, 6])
        XCTAssertEqual(samples.map(\.time), [at(0), at(1), at(10), at(11)])
    }

    func testOnlyTheWindowIsKept() {
        var history = ValueHistory(window: 60, capacity: 1000)
        for second in 0...200 {
            history.record(Double(second), for: "x", at: at(Double(second)))
        }
        let samples = history.samples(for: "x")
        // Old samples may outstay the window by a little before they are removed.
        XCTAssertGreaterThanOrEqual(samples.first?.time ?? .distantPast, at(200 - 60 - 3))
        XCTAssertEqual(samples.last?.value, 200)
        // Extremes are since the last reset, not over the window.
        XCTAssertEqual(history.minimum(for: "x"), 0)
        XCTAssertEqual(history.maximum(for: "x"), 200)
    }

    func testMemoryStaysBoundedAndPeaksSurviveThinning() {
        let window: TimeInterval = 600
        var history = ValueHistory(window: window, capacity: 400)
        // Ten minutes at fourteen samples a second, a smooth wave with one spike in the
        // first minute.
        let rate = 14.0
        var most = 0
        for tick in 0..<Int(window * rate) {
            let seconds = Double(tick) / rate
            let value = tick == 300 ? 9000 : 2000 + 500 * sin(seconds / 10)
            history.record(value, for: "rpm", at: at(seconds))
            most = max(most, history.samples(for: "rpm").count)
        }

        XCTAssertLessThanOrEqual(most, 400)
        let samples = history.samples(for: "rpm")
        XCTAssertTrue(samples.contains { $0.value == 9000 }, "the spike was thinned away")
        XCTAssertEqual(samples.map(\.time), samples.map(\.time).sorted())
        // The newest samples are kept as they came.
        let newest = samples.suffix(100)
        for (earlier, later) in zip(newest, newest.dropFirst()) {
            XCTAssertEqual(later.time.timeIntervalSince(earlier.time), 1 / rate, accuracy: 1e-6)
        }
        // The thinned samples still reach back most of the window.
        XCTAssertLessThan(samples.first?.time ?? .distantFuture, at(60))
    }

    func testTheSeriesCoversTheSpanAsked() {
        var history = ValueHistory()
        for second in 0...100 {
            history.record(Double(second), for: "x", at: at(Double(second)))
        }
        let series = history.series(for: "x", seconds: 30, points: 100, now: at(100))
        XCTAssertEqual(values(series), (70...100).map(Double.init))

        // Samples after `now` are left out.
        let earlier = history.series(for: "x", seconds: 10, points: 100, now: at(50))
        XCTAssertEqual(values(earlier), (40...50).map(Double.init))

        XCTAssertEqual(history.series(for: "x", seconds: 10, points: 100, now: at(500)), [])
        XCTAssertEqual(history.series(for: "x", seconds: 30, points: 0, now: at(100)), [])
        XCTAssertEqual(history.series(for: "y", seconds: 30, points: 10, now: at(100)), [])
        XCTAssertEqual(values(history.series(for: "x", seconds: 30, points: 1, now: at(100))), [100])
    }

    func testReducingASeriesKeepsItsPeaks() {
        var history = ValueHistory()
        for tick in 0..<1000 {
            let value: Double
            switch tick {
            case 123: value = 50
            case 777: value = -50
            default: value = Double(tick % 2)
            }
            history.record(value, for: "x", at: at(Double(tick) / 10))
        }

        let series = history.series(for: "x", seconds: 200, points: 40, now: at(100))
        XCTAssertLessThanOrEqual(series.count, 40)
        XCTAssertGreaterThan(series.count, 20)
        XCTAssertEqual(series.map(\.value).max(), 50)
        XCTAssertEqual(series.map(\.value).min(), -50)
        XCTAssertEqual(series.map(\.time), series.map(\.time).sorted())
    }

    func testPlottingPlacesSamplesInAUnitSquare() {
        let samples = [
            ValueHistory.Sample(time: at(40), value: 1000),
            ValueHistory.Sample(time: at(70), value: 3000),
            ValueHistory.Sample(time: at(100), value: 2000),
        ]
        let points = ValueHistory.plot(samples, seconds: 60, now: at(100))
        XCTAssertEqual(points.map(\.x), [0, 0.5, 1])
        XCTAssertEqual(points.map(\.y), [0, 1, 0.5])

        // Before the span is held at its start; a flat line is drawn across the middle.
        let flat = [
            ValueHistory.Sample(time: at(0), value: 7),
            ValueHistory.Sample(time: at(100), value: 7),
        ]
        XCTAssertEqual(ValueHistory.plot(flat, seconds: 60, now: at(100)),
                       [ValueHistory.PlotPoint(x: 0, y: 0.5), ValueHistory.PlotPoint(x: 1, y: 0.5)])
        XCTAssertEqual(ValueHistory.plot([], seconds: 60, now: at(100)), [])
        XCTAssertEqual(ValueHistory.plot(flat, seconds: 0, now: at(100)), [])
    }

    func testExtremesOfARun() {
        func run(_ values: [Double]) -> [Double] {
            let samples = values.enumerated().map { ValueHistory.Sample(time: at(Double($0.offset)), value: $0.element) }
            return ValueHistory.extremes(of: samples[...]).map(\.value)
        }
        XCTAssertEqual(run([]), [])
        XCTAssertEqual(run([3]), [3])
        XCTAssertEqual(run([1, 5, 2]), [1, 5])
        XCTAssertEqual(run([5, 1, 2]), [5, 1])
        XCTAssertEqual(run([4, 4, 4]), [4, 4])
    }

    func testExtremesResetForOneValueOrAll() {
        var history = ValueHistory()
        history.record(["rpm": 800, "iat": 30], at: at(0))
        history.record(["rpm": 5000, "iat": 10], at: at(1))
        history.record(["rpm": 2000, "iat": 20], at: at(2))
        XCTAssertEqual(history.minimum(for: "rpm"), 800)
        XCTAssertEqual(history.maximum(for: "rpm"), 5000)
        XCTAssertEqual(history.minimum(for: "iat"), 10)
        XCTAssertEqual(history.maximum(for: "iat"), 30)

        // A reset starts over from the latest value, and the samples stay.
        history.resetExtremes(for: "rpm")
        XCTAssertEqual(history.minimum(for: "rpm"), 2000)
        XCTAssertEqual(history.maximum(for: "rpm"), 2000)
        XCTAssertEqual(history.samples(for: "rpm").count, 3)
        XCTAssertEqual(history.minimum(for: "iat"), 10)

        history.record(["rpm": 2500, "iat": 25], at: at(3))
        XCTAssertEqual(history.maximum(for: "rpm"), 2500)
        XCTAssertEqual(history.minimum(for: "rpm"), 2000)

        history.resetAllExtremes()
        XCTAssertEqual(history.minimum(for: "rpm"), 2500)
        XCTAssertEqual(history.maximum(for: "iat"), 25)
        XCTAssertEqual(history.minimum(for: "iat"), 25)

        // Resetting a value never seen does nothing.
        history.resetExtremes(for: "speed")
        XCTAssertNil(history.minimum(for: "speed"))
    }

    func testAClockSetBackStartsTheSamplesOver() {
        var history = ValueHistory()
        history.record(1, for: "x", at: at(100))
        history.record(9, for: "x", at: at(101))
        history.record(4, for: "x", at: at(50))
        XCTAssertEqual(values(history.samples(for: "x")), [4])
        XCTAssertEqual(history.maximum(for: "x"), 9)
    }
}
