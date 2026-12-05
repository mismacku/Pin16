import Foundation

/// Times 0-60 mph, the eighth mile and the quarter mile from a standing start, using the
/// truck's own speed reading.
///
/// It arms once the truck has stood still for `armingSeconds`, starts the clock at the
/// last reading that showed it still, and then:
///
/// * 0-60 mph is the time the speed crossed 60 mph, interpolated between the readings
///   either side;
/// * the eighth and quarter mile come from adding up distance (speed between readings, by
///   the trapezoid rule) to 660 and 1,320 ft, with the time interpolated within the last
///   interval and the speed there as the trap speed.
///
/// A run is abandoned if the speed falls back more than `abandonDrop` below its highest,
/// comes back to a stop, or the readings stop for more than two seconds. Whatever it had
/// reached by then still counts.
///
/// Accuracy: speed comes in whole km/h about seven times a second (one reading every
/// 0.14 s or so). The start can only be placed at the last still reading, up to one
/// interval before the truck moved, and the speed it reads lags the truck by up to one
/// interval and up to 1 km/h; at full throttle the 1 km/h steps alone move the 60 mph
/// crossing by about 0.05 s. Synthetic runs fed that way stay within 0.1 s of the true
/// times, so allow about ±0.15 s. The reading is the speedometer's, so tyre size and
/// wheel spin count too.
public struct SprintTimer: Sendable {

    public enum Phase: Equatable, Sendable {
        /// The truck has not yet stood still for long enough.
        case waitingForStop
        /// Standing still and armed: the clock starts when it moves.
        case ready
        /// A run under way, started at this time.
        case running(started: Date)
    }

    /// How long the truck must stand still to arm, in seconds.
    public static let armingSeconds: TimeInterval = 1
    /// How far, in km/h, the speed may fall below its highest before the run is abandoned.
    public static let abandonDrop = 5.0
    /// 60 mph in km/h.
    public static let sixtyMPH = 96.56064
    /// An eighth and a quarter of a mile, in metres.
    public static let eighthMile = 201.168
    public static let quarterMile = 402.336

    public private(set) var phase: Phase = .waitingForStop
    /// What the run under way has reached so far; nil between runs.
    public private(set) var current: SprintResult?

    private var last: (time: Date, speed: Double)?
    private var stillSince: Date?
    /// Metres since the start, and the highest speed in km/h, of the run under way.
    private var metres = 0.0
    private var peak = 0.0

    public init() {}

    /// Starts again from waiting for a stop, dropping any run under way.
    public mutating func reset() {
        phase = .waitingForStop
        current = nil
        last = nil
        stillSince = nil
    }

    /// Takes a speed reading in km/h. Returns the run when one ends, finished or
    /// abandoned, if it reached at least one mark.
    public mutating func add(speedKmh speed: Double, at time: Date) -> SprintResult? {
        let before = last
        if let before = before, time <= before.time { return nil }
        last = (time, speed)
        let gap = before.map { time.timeIntervalSince($0.time) > TripComputer.longestGap } ?? true

        switch phase {
        case .waitingForStop, .ready:
            if speed > 0 {
                if phase == .ready, let before = before, !gap, before.speed == 0 {
                    phase = .running(started: before.time)
                    current = SprintResult(started: before.time)
                    metres = 0
                    peak = 0
                    return advance(from: before, to: (time, speed))
                }
                phase = .waitingForStop
                stillSince = nil
            } else {
                if gap || stillSince == nil {
                    stillSince = time
                }
                if let since = stillSince, time.timeIntervalSince(since) >= Self.armingSeconds {
                    phase = .ready
                }
            }
            return nil

        case .running:
            guard let before = before, !gap else { return end(stillAt: nil) }
            return advance(from: before, to: (time, speed))
        }
    }

    /// Adds one interval to the run under way and checks each mark.
    private mutating func advance(from a: (time: Date, speed: Double), to b: (time: Date, speed: Double)) -> SprintResult? {
        guard var run = current else { return nil }
        let seconds = b.time.timeIntervalSince(a.time)
        let metresBefore = metres
        metres += (a.speed + b.speed) / 2 / 3.6 * seconds
        let startOffset = a.time.timeIntervalSince(run.started)

        if run.zeroToSixty == nil, a.speed < Self.sixtyMPH, b.speed >= Self.sixtyMPH {
            let share = (Self.sixtyMPH - a.speed) / (b.speed - a.speed)
            run.zeroToSixty = startOffset + share * seconds
        }
        for (mark, isQuarter) in [(Self.eighthMile, false), (Self.quarterMile, true)] {
            let done = isQuarter ? run.quarterMile != nil : run.eighthMile != nil
            guard !done, metresBefore < mark, metres >= mark else { continue }
            let share = (mark - metresBefore) / (metres - metresBefore)
            let pass = SprintResult.Pass(
                seconds: startOffset + share * seconds,
                trapMPH: (a.speed + share * (b.speed - a.speed)) / FuelEconomy.kilometresPerMile
            )
            if isQuarter { run.quarterMile = pass } else { run.eighthMile = pass }
        }
        current = run

        peak = max(peak, b.speed)
        if run.quarterMile != nil {
            return end(stillAt: nil)
        }
        if b.speed == 0 {
            return end(stillAt: b.time)
        }
        if b.speed < peak - Self.abandonDrop {
            return end(stillAt: nil)
        }
        return nil
    }

    /// Ends the run under way and hands back what it reached.
    private mutating func end(stillAt time: Date?) -> SprintResult? {
        let run = current
        current = nil
        phase = .waitingForStop
        stillSince = time
        guard let run = run, run.hasAMark else { return nil }
        return run
    }
}

/// One run's times, in seconds from the start.
public struct SprintResult: Codable, Equatable, Sendable {

    /// A time over a distance and the speed at the end of it.
    public struct Pass: Codable, Equatable, Sendable {
        public var seconds: Double
        public var trapMPH: Double

        public init(seconds: Double, trapMPH: Double) {
            self.seconds = seconds
            self.trapMPH = trapMPH
        }
    }

    public var started: Date
    public var zeroToSixty: Double?
    public var eighthMile: Pass?
    public var quarterMile: Pass?

    public init(started: Date, zeroToSixty: Double? = nil, eighthMile: Pass? = nil, quarterMile: Pass? = nil) {
        self.started = started
        self.zeroToSixty = zeroToSixty
        self.eighthMile = eighthMile
        self.quarterMile = quarterMile
    }

    public var hasAMark: Bool {
        zeroToSixty != nil || eighthMile != nil || quarterMile != nil
    }
}

/// The last run and the best of each mark, kept between launches.
public struct SprintRecords: Codable, Equatable, Sendable {
    public private(set) var last: SprintResult?
    public private(set) var bestZeroToSixty: Double?
    public private(set) var bestEighthMile: SprintResult.Pass?
    public private(set) var bestQuarterMile: SprintResult.Pass?

    public init() {}

    /// Makes a run the last, and keeps each of its marks that beats the best.
    public mutating func add(_ run: SprintResult) {
        last = run
        if let time = run.zeroToSixty, time < (bestZeroToSixty ?? .infinity) {
            bestZeroToSixty = time
        }
        if let pass = run.eighthMile, pass.seconds < (bestEighthMile?.seconds ?? .infinity) {
            bestEighthMile = pass
        }
        if let pass = run.quarterMile, pass.seconds < (bestQuarterMile?.seconds ?? .infinity) {
            bestQuarterMile = pass
        }
    }

    /// Shows a run as the last without touching the bests: for a replayed recording.
    public mutating func show(_ run: SprintResult) {
        last = run
    }

    /// Clears the bests, keeping the last run.
    public mutating func resetBests() {
        bestZeroToSixty = nil
        bestEighthMile = nil
        bestQuarterMile = nil
    }
}
