import Foundation

/// The recent past of every live value, for graphs, and the lowest and highest each has
/// been since the owner last reset them.
///
/// Values arrive up to about fourteen times a second for as long as the app is connected,
/// so what is kept is bounded two ways: nothing older than `window`, and no more than
/// `capacity` samples per value. When a value goes over its capacity, all but its newest
/// half are thinned to the lowest and highest sample in each short stretch of time, so a
/// spike survives thinning where plain decimation could drop it. A run of equal values
/// is kept as its first and last sample, which draws the same line.
///
/// Values are kept in each field's own unit, as the rules file has it. Every conversion
/// to a displayed unit rises with the value, so the lowest and highest stay the same.
public struct ValueHistory: Sendable {

    public struct Sample: Equatable, Sendable {
        public var time: Date
        public var value: Double

        public init(time: Date, value: Double) {
            self.time = time
            self.value = value
        }
    }

    /// How far back samples are kept, in seconds.
    public let window: TimeInterval
    /// The most samples kept for one value.
    public let capacity: Int

    /// One value's samples, oldest first, and its extremes since the last reset.
    private struct Track: Sendable {
        var samples: [Sample] = []
        var minimum: Double?
        var maximum: Double?
    }

    private var tracks: [String: Track] = [:]

    /// - Parameters:
    ///   - window: how many seconds of samples to keep. Ten minutes by default.
    ///   - capacity: the most samples to keep per value; at least 16.
    public init(window: TimeInterval = 600, capacity: Int = 4000) {
        self.window = max(window, 1)
        self.capacity = max(capacity, 16)
    }

    /// The length of the stretches the older samples are thinned to. Chosen so that a
    /// whole window of thinned samples (two per stretch) takes at most a quarter of the
    /// capacity, which with the untouched newest half keeps a value under its capacity.
    private var thinningStretch: TimeInterval {
        window * 8 / Double(capacity)
    }

    /// How long past the window samples may stay before they are removed, so that
    /// removing them is not work done on every sample.
    private var expirySlack: TimeInterval {
        window / 20
    }

    // MARK: Recording

    /// Records every value in a pass of live data, all at the same time.
    public mutating func record(_ values: [String: Double], at time: Date) {
        for (field, value) in values {
            record(value, for: field, at: time)
        }
    }

    /// Records one value. Values that are not finite are ignored. A sample earlier than
    /// the value's latest means the phone's clock was set back: its samples start over,
    /// while its extremes are kept.
    public mutating func record(_ value: Double, for field: String, at time: Date) {
        guard value.isFinite else { return }
        var track = tracks[field] ?? Track()

        track.minimum = min(track.minimum ?? value, value)
        track.maximum = max(track.maximum ?? value, value)

        if let last = track.samples.last, time < last.time {
            track.samples.removeAll()
        }

        let count = track.samples.count
        if count >= 2, track.samples[count - 1].value == value, track.samples[count - 2].value == value {
            // The run of equal values goes on: move its end rather than add a sample.
            track.samples[count - 1].time = time
        } else {
            track.samples.append(Sample(time: time, value: value))
        }

        if let first = track.samples.first, first.time < time.addingTimeInterval(-(window + expirySlack)) {
            expire(&track, now: time)
        }
        if track.samples.count > capacity {
            expire(&track, now: time)
            thin(&track)
        }
        tracks[field] = track
    }

    /// Removes the samples older than the window.
    private func expire(_ track: inout Track, now: Date) {
        let cutoff = now.addingTimeInterval(-window)
        if let keep = track.samples.firstIndex(where: { $0.time >= cutoff }) {
            track.samples.removeFirst(keep)
        } else {
            track.samples.removeAll()
        }
    }

    /// Thins all but the newest half of the samples to the lowest and highest in each
    /// stretch. Stretches are counted from a fixed time, so thinning samples again
    /// leaves them as they are.
    private func thin(_ track: inout Track) {
        let newest = capacity / 2
        guard track.samples.count > newest else { return }
        let split = track.samples.count - newest
        let older = track.samples[..<split]
        let stretch = thinningStretch

        var thinned: [Sample] = []
        var bucket: [Sample] = []
        var bucketKey: Double?
        for sample in older {
            let key = (sample.time.timeIntervalSinceReferenceDate / stretch).rounded(.down)
            if key != bucketKey, !bucket.isEmpty {
                thinned += Self.extremes(of: bucket[...])
                bucket.removeAll(keepingCapacity: true)
            }
            bucketKey = key
            bucket.append(sample)
        }
        if !bucket.isEmpty {
            thinned += Self.extremes(of: bucket[...])
        }
        track.samples = thinned + track.samples[split...]
    }

    /// The lowest and the highest sample of a run, in time order: one sample when they
    /// are the same one. Of equal lowest values the first is taken, of equal highest the
    /// last, so a flat run keeps both its ends.
    static func extremes(of run: ArraySlice<Sample>) -> [Sample] {
        guard var low = run.first.map({ (index: run.startIndex, value: $0.value) }) else { return [] }
        var high = low
        for index in run.indices {
            let value = run[index].value
            if value < low.value {
                low = (index, value)
            }
            if value >= high.value {
                high = (index, value)
            }
        }
        if low.index == high.index {
            return [run[low.index]]
        }
        return low.index < high.index ? [run[low.index], run[high.index]] : [run[high.index], run[low.index]]
    }

    // MARK: Reading

    /// Every sample kept for a value, oldest first.
    public func samples(for field: String) -> [Sample] {
        tracks[field]?.samples ?? []
    }

    /// The value's newest sample.
    public func latest(for field: String) -> Sample? {
        tracks[field]?.samples.last
    }

    /// The value's samples from the last `seconds` before `now`, reduced to at most
    /// `points` for drawing. The samples are split into runs of equal count and each run
    /// gives its lowest and highest, so peaks stay visible however far it is reduced.
    public func series(for field: String, seconds: TimeInterval, points: Int, now: Date) -> [Sample] {
        guard points > 0, let samples = tracks[field]?.samples else { return [] }
        let start = now.addingTimeInterval(-seconds)
        let first = samples.firstIndex(where: { $0.time >= start }) ?? samples.endIndex
        let last = samples.lastIndex(where: { $0.time <= now }).map { $0 + 1 } ?? samples.startIndex
        guard first < last else { return [] }
        let shown = samples[first..<last]
        if shown.count <= points {
            return Array(shown)
        }
        if points == 1 {
            return [shown[shown.endIndex - 1]]
        }

        let runs = points / 2
        var reduced: [Sample] = []
        reduced.reserveCapacity(points)
        for run in 0..<runs {
            let lower = shown.startIndex + shown.count * run / runs
            let upper = shown.startIndex + shown.count * (run + 1) / runs
            if lower < upper {
                reduced += Self.extremes(of: shown[lower..<upper])
            }
        }
        return reduced
    }

    /// A sample placed in a box one unit square, for drawing a small graph.
    public struct PlotPoint: Equatable, Sendable {
        /// 0 at the start of the span, 1 at its end.
        public var x: Double
        /// 0 at the lowest value drawn, 1 at the highest; 0.5 for all of a flat line.
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// Places samples in a unit square: across by time over the `seconds` that end at
    /// `now`, up by value between the lowest and highest of them. The line's shape does
    /// not depend on the unit, so samples can be drawn in the field's own.
    public static func plot(_ samples: [Sample], seconds: TimeInterval, now: Date) -> [PlotPoint] {
        guard seconds > 0, let low = samples.map(\.value).min(), let high = samples.map(\.value).max() else {
            return []
        }
        let start = now.addingTimeInterval(-seconds)
        let range = high - low
        return samples.map { sample in
            let x = min(max(sample.time.timeIntervalSince(start) / seconds, 0), 1)
            let y = range > 0 ? (sample.value - low) / range : 0.5
            return PlotPoint(x: x, y: y)
        }
    }

    /// The lowest the value has been since its extremes were last reset.
    public func minimum(for field: String) -> Double? {
        tracks[field]?.minimum
    }

    /// The highest the value has been since its extremes were last reset.
    public func maximum(for field: String) -> Double? {
        tracks[field]?.maximum
    }

    // MARK: Resetting

    /// Starts a value's lowest and highest over from its latest sample, or from the next
    /// one if it has none. Its samples are kept.
    public mutating func resetExtremes(for field: String) {
        guard var track = tracks[field] else { return }
        let latest = track.samples.last?.value
        track.minimum = latest
        track.maximum = latest
        tracks[field] = track
    }

    /// Starts every value's lowest and highest over.
    public mutating func resetAllExtremes() {
        for field in Array(tracks.keys) {
            resetExtremes(for: field)
        }
    }
}
