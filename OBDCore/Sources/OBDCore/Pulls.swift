import Foundation

// Full-throttle pulls found in a recording, and a report of each.
//
// The truck's blower is centrifugal, so boost climbs with engine speed and a pull is
// where the engine is worked hardest: what it made, how much timing it kept, how warm
// the intake air got and where it shifted. Everything here is worked out from rows
// already recorded; nothing is asked of the truck.

/// A lowest and a highest value over a pull, in the rules file's own units.
public struct PullRange: Codable, Hashable, Sendable {
    public var lowest: Double
    public var highest: Double

    public init(lowest: Double, highest: Double) {
        self.lowest = lowest
        self.highest = highest
    }

    /// The range with one more value in it.
    func including(_ value: Double) -> PullRange {
        PullRange(lowest: min(lowest, value), highest: max(highest, value))
    }
}

/// One upshift during a pull.
public struct PullShift: Codable, Hashable, Sendable {
    /// The gear it left and the gear it entered, when the recording has the commanded
    /// gear; nil when the shift was found from engine speed alone.
    public var fromGear: Int?
    public var toGear: Int?
    /// Seconds into the recording, at the engine speed's peak just before it dropped.
    public var at: TimeInterval
    /// The highest engine speed in the second before the drop, in rpm.
    public var rpmBefore: Double

    public init(fromGear: Int?, toGear: Int?, at: TimeInterval, rpmBefore: Double) {
        self.fromGear = fromGear
        self.toGear = toGear
        self.at = at
        self.rpmBefore = rpmBefore
    }
}

/// One row of a pull, for drawing it.
public struct PullPoint: Codable, Hashable, Sendable {
    /// Seconds since the pull started.
    public var seconds: Double
    public var rpm: Double?
    /// Estimated boost in kPa above barometric pressure.
    public var boost: Double?

    public init(seconds: Double, rpm: Double?, boost: Double?) {
        self.seconds = seconds
        self.rpm = rpm
        self.boost = boost
    }
}

/// What one pull did, from the rows inside it. Values are in the rules file's own units
/// (km/h, °C, kPa, degrees, percent, volts); `PullFormat` turns them into imperial for
/// the screen. A value the recording does not have is nil, never zero.
public struct PullReport: Codable, Hashable, Sendable {
    /// Seconds into the recording when the pedal went down.
    public var start: TimeInterval
    /// Seconds the pedal stayed down.
    public var duration: TimeInterval

    /// Road speed at the first and last row, km/h.
    public var speedStart: Double?
    public var speedEnd: Double?
    /// Engine speed, rpm.
    public var rpmLowest: Double?
    public var rpmHighest: Double?

    /// Estimated boost, kPa above barometric, and the engine speed it came at.
    public var peakBoost: Double?
    public var peakBoostRPM: Double?
    /// Estimated engine power in hp and torque in lb-ft, worked out as the Power screen
    /// does, and the engine speed at each.
    public var peakPower: Double?
    public var peakPowerRPM: Double?
    public var peakTorque: Double?
    public var peakTorqueRPM: Double?

    /// Ignition advance, degrees.
    public var advance: PullRange?
    /// Fuel trims, percent.
    public var longTrimBank1: PullRange?
    public var longTrimBank2: PullRange?
    public var shortTrimBank1: PullRange?
    public var shortTrimBank2: PullRange?
    /// Oxygen sensor voltage, and how many distinct readings that rests on: the block is
    /// read only every couple of seconds, so a pull may hold three or four.
    public var o2Voltage: PullRange?
    public var o2Readings: Int

    /// Temperatures, °C.
    public var intakeStart: Double?
    public var intakeEnd: Double?
    public var coolantEnd: Double?
    public var transmissionEnd: Double?

    public var shifts: [PullShift]

    /// The rows the report rests on, and how many there were a second.
    public var rowCount: Int
    public var rowsPerSecond: Double

    /// Engine speed and estimated boost across the pull.
    public var trace: [PullPoint]

    public init(start: TimeInterval, duration: TimeInterval) {
        self.start = start
        self.duration = duration
        o2Readings = 0
        shifts = []
        rowCount = 0
        rowsPerSecond = 0
        trace = []
    }

    /// How much the intake air warmed over the pull, °C.
    public var intakeRise: Double? {
        guard let first = intakeStart, let last = intakeEnd else { return nil }
        return last - first
    }

    /// The report rests on rows too far apart to catch a short peak: an older recording
    /// of one row a second.
    public var isCoarse: Bool {
        rowsPerSecond < PullFinder.fineRowsPerSecond
    }
}

/// What the accelerator pedal's sensor reads with the pedal released and with it on the
/// floor, in percent. The sensor does not run from 0 to 100: on this truck it reads 15.7
/// with the foot off and 76.5 on the floor (Toyota's data list allows 10 to 22 and 52 to
/// 90). So "how far down" is worked out between the two.
public struct PedalRange: Codable, Hashable, Sendable {
    public var released: Double
    public var floored: Double

    public init(released: Double, floored: Double) {
        self.released = released
        self.floored = floored
    }

    /// The truck's own readings, used until others are set in Settings. Measured
    /// 2026-12-06 with the key on and the engine off: the second pedal sensor read 31.8
    /// released and 92.5 on the floor, and this one reads 16.1 below it all the way
    /// through the truck's first log.
    public static let standard = PedalRange(released: 15.7, floored: 76.5)

    /// The two readings are far enough apart to measure travel between.
    public var isUsable: Bool {
        released.isFinite && floored.isFinite && floored - released >= 10
    }

    /// How far down the pedal is at `reading`, in percent of its travel: 0 released, 100
    /// on the floor. An unusable range falls back to `standard`.
    public func travel(at reading: Double) -> Double {
        let range = isUsable ? self : PedalRange.standard
        return (reading - range.released) / (range.floored - range.released) * 100
    }

    /// The sensor's reading at a share of the travel: the other way round.
    public func reading(atTravel percent: Double) -> Double {
        let range = isUsable ? self : PedalRange.standard
        return range.released + (range.floored - range.released) * percent / 100
    }
}

/// Finds full-throttle pulls in a recording and works out each one's report.
public enum PullFinder {

    /// Pedal travel, percent, at or above which the pedal counts as down (see
    /// `PedalRange`: this is a share of the pedal's travel, not the sensor's raw reading).
    public static let pedalThreshold = 85.0
    /// As the throttle snaps open, air rushing in to fill the manifold passes the airflow
    /// meter before the engine can use it, and for a row or two the boost, power and
    /// torque worked out from airflow read far too high (the truck's first log has +8.9
    /// psi at 890 rpm from a blip of the pedal). So no estimate is taken from a row until
    /// the throttle has been this many seconds without rising...
    public static let settleSeconds = 0.5
    /// ...by more than this many points of its own reading.
    public static let throttleRise = 5.0
    /// The shortest time the pedal must stay down to count as a pull, seconds.
    public static let minimumSeconds = 1.5
    /// The longest gap in a pull that does not end it, seconds: a row with the pedal read
    /// lower, or not read at all. At one row a second a single row is longer than this,
    /// so the gap allowed is never less than one row (see `allowedGap`).
    public static let longestGap = 0.4
    /// A fall in engine speed of this share or more...
    public static let shiftDrop = 0.15
    /// ...within this many seconds, with the pedal down, is an upshift when the
    /// recording has no commanded gear.
    public static let shiftWindow = 0.7
    /// How far back from the gear reading's change the engine speed's peak is looked for,
    /// seconds: the gear is read about once a second, so it can change in the column up to
    /// a second after the shift.
    public static let gearLag = 1.2
    /// Rows a second at or above which a report counts as fine-grained.
    public static let fineRowsPerSecond = 2.0
    /// Engine speed at or above which the engine counts as running, as the Power screen
    /// has it: power is not worked out below it.
    public static let runningRPM = 400.0

    /// The fields a report reads.
    static let neededFields: Set<String> = [
        "accel_pedal", "rpm", "speed", "maf", "iat", "throttle", "coolant", "atf_temp",
        "advance", "trim_b1", "trim_b2", "short_trim_b1", "short_trim_b2", "o2_voltage",
        "gear_commanded", StandardFields.barometer.name, "lambda_b1", "lambda_b2",
    ]

    /// The throttle's reading in one row.
    struct ThrottleReading: Equatable {
        var time: TimeInterval
        var throttle: Double
    }

    /// A pull's rows, by index into the reading, and when the pedal was seen to come up.
    struct Span: Equatable {
        var first: Int
        var last: Int
        var end: TimeInterval
    }

    /// Every pull in the reading, in time order. `fuelCorrection` is the one in Settings,
    /// which the power estimate uses as the Power screen does.
    public static func reports(
        in reading: CaptureReading,
        rules: Rules,
        fuelCorrection: Double = 1,
        pedal: PedalRange = .standard
    ) -> [PullReport] {
        let fields = rules.fields.filter { neededFields.contains($0.name) }
        let used = Rules(fields: fields)
        let spans = spans(in: reading, rules: used, pedal: pedal)
        guard !spans.isEmpty else { return [] }

        // One pass forward, carrying each value until it is read again, as the recording
        // itself does for its slower blocks; the rows inside a pull are kept.
        var carried: [String: Double] = [:]
        var reports: [PullReport] = []
        var spanIndex = 0
        var rowsOfSpan: [[String: Double]] = []
        // The throttle in the last few rows before a pull, so that its first rows can be
        // seen to follow the throttle opening (see `settled`).
        var recent: [ThrottleReading] = []
        var leadIn: [ThrottleReading] = []
        for (index, row) in reading.rows.enumerated() {
            for (name, value) in used.decode(row.replies) {
                carried[name] = value
            }
            guard spanIndex < spans.count else { break }
            let span = spans[spanIndex]
            if index == span.first {
                leadIn = recent
            }
            if index >= span.first && index <= span.last {
                rowsOfSpan.append(carried)
            }
            if index == span.last {
                reports.append(report(
                    span: span, values: rowsOfSpan, reading: reading, correction: fuelCorrection, leadIn: leadIn
                ))
                rowsOfSpan = []
                spanIndex += 1
            }
            if let throttle = carried["throttle"] {
                recent.append(ThrottleReading(time: row.elapsed, throttle: throttle))
                if recent.count > 8 {
                    recent.removeFirst()
                }
            }
        }
        return reports
    }

    /// The typical time between rows, seconds: the median gap.
    static func rowInterval(of reading: CaptureReading) -> TimeInterval {
        let rows = reading.rows
        guard rows.count >= 2 else { return 0 }
        var gaps: [TimeInterval] = []
        gaps.reserveCapacity(rows.count - 1)
        for index in 1..<rows.count {
            gaps.append(rows[index].elapsed - rows[index - 1].elapsed)
        }
        gaps.sort()
        return gaps[gaps.count / 2]
    }

    /// The longest gap a pull can have without ending: `longestGap`, or a little over one
    /// row where rows are further apart than that.
    static func allowedGap(rowInterval: TimeInterval) -> TimeInterval {
        max(longestGap, rowInterval * 1.1)
    }

    /// Where the pedal was down long enough, with short gaps bridged.
    static func spans(in reading: CaptureReading, rules: Rules, pedal range: PedalRange = .standard) -> [Span] {
        guard let pedal = rules.fields.first(where: { $0.name == "accel_pedal" }),
              let key = Poll(key: pedal.poll)?.key else { return [] }
        let rows = reading.rows
        let gap = allowedGap(rowInterval: rowInterval(of: reading))

        var spans: [Span] = []
        var first: Int?
        var last: Int?
        // When the pedal was first seen up (or unread) after the last row it was down.
        var upSince: TimeInterval?

        func close(end: TimeInterval) {
            if let first = first, let last = last, end - rows[first].elapsed >= minimumSeconds {
                spans.append(Span(first: first, last: last, end: end))
            }
            first = nil
            last = nil
            upSince = nil
        }

        for (index, row) in rows.enumerated() {
            let value = row.replies[key].flatMap { pedal.extract($0) }
            let isDown = value.map { range.travel(at: $0) >= pedalThreshold } ?? false
            if let since = upSince, row.elapsed - since > gap {
                close(end: since)
            }
            if isDown {
                if first == nil {
                    first = index
                }
                last = index
                upSince = nil
            } else if last != nil && upSince == nil {
                upSince = row.elapsed
            }
        }
        if last != nil {
            close(end: upSince ?? rows[rows.count - 1].elapsed)
        }
        return spans
    }

    /// The report of one pull from its rows' carried values.
    static func report(span: Span, values: [[String: Double]], reading: CaptureReading, correction: Double,
                       leadIn: [ThrottleReading] = []) -> PullReport {
        let rows = reading.rows
        let startTime = rows[span.first].elapsed
        var report = PullReport(start: startTime, duration: max(span.end - startTime, 0))
        let times = (span.first...span.last).map { rows[$0].elapsed }

        report.rowCount = values.count
        if report.duration > 0 {
            report.rowsPerSecond = Double(values.count) / report.duration
        }

        report.speedStart = values.first?["speed"]
        report.speedEnd = values.last?["speed"]
        report.intakeStart = values.first?["iat"]
        report.intakeEnd = values.last?["iat"]
        report.coolantEnd = values.last?["coolant"]
        report.transmissionEnd = values.last?["atf_temp"]

        // No estimate is taken while the throttle is still opening (see `settleSeconds`).
        let isSettled = settled(values: values, times: times, leadIn: leadIn)

        var lastO2: Double?
        for (offset, row) in values.enumerated() {
            let rpm = row["rpm"]
            if let rpm = rpm {
                report.rpmLowest = min(report.rpmLowest ?? rpm, rpm)
                report.rpmHighest = max(report.rpmHighest ?? rpm, rpm)
            }

            let boost = isSettled[offset] ? BoostEstimate.boost(from: row) : nil
            if let boost = boost, boost > (report.peakBoost ?? -Double.infinity) {
                report.peakBoost = boost
                report.peakBoostRPM = rpm
            }

            // The same arithmetic as `DriveComputer`, so the numbers agree with the Power
            // screen's.
            if isSettled[offset], let rpm = rpm, rpm >= runningRPM,
               let grams = FuelEconomy.gramsPerSecond(from: row, correction: correction) {
                let power = PowerEstimate.engineHorsepower(fuelGramsPerSecond: grams, lambda: FuelEconomy.lambda(from: row))
                if power > (report.peakPower ?? -Double.infinity) {
                    report.peakPower = power
                    report.peakPowerRPM = rpm
                }
                if let torque = PowerEstimate.torque(horsepower: power, rpm: rpm),
                   torque > (report.peakTorque ?? -Double.infinity) {
                    report.peakTorque = torque
                    report.peakTorqueRPM = rpm
                }
            }

            report.advance = widen(report.advance, row["advance"])
            report.longTrimBank1 = widen(report.longTrimBank1, row["trim_b1"])
            report.longTrimBank2 = widen(report.longTrimBank2, row["trim_b2"])
            report.shortTrimBank1 = widen(report.shortTrimBank1, row["short_trim_b1"])
            report.shortTrimBank2 = widen(report.shortTrimBank2, row["short_trim_b2"])
            if let o2 = row["o2_voltage"] {
                report.o2Voltage = widen(report.o2Voltage, o2)
                if o2 != lastO2 {
                    report.o2Readings += 1
                    lastO2 = o2
                }
            }

            report.trace.append(PullPoint(seconds: times[offset] - startTime, rpm: rpm, boost: boost))
        }

        let hasGear = values.contains { $0["gear_commanded"] != nil }
        report.shifts = hasGear
            ? gearShifts(values: values, times: times)
            : speedShifts(values: values, times: times, rowInterval: rowInterval(of: reading))
        return report
    }

    /// Whether each row's estimates can be trusted: false while the throttle is still
    /// opening or has only just opened (see `settleSeconds`). A row is unsettled when the
    /// throttle reads more than `throttleRise` above its lowest reading in the
    /// `settleSeconds` before it, or above the row before that where rows are further
    /// apart. A recording without the throttle has every row settled. `leadIn` is the
    /// throttle in the rows just before these, which is where a pull's throttle opens.
    static func settled(values: [[String: Double]], times: [TimeInterval], leadIn: [ThrottleReading] = []) -> [Bool] {
        let allTimes = leadIn.map(\.time) + times
        let throttles: [Double?] = leadIn.map { Optional($0.throttle) } + values.map { $0["throttle"] }
        var out = [Bool](repeating: true, count: values.count)
        var low = 0
        for index in leadIn.count..<throttles.count {
            guard let throttle = throttles[index] else { continue }
            while low < index, allTimes[index] - allTimes[low] > settleSeconds {
                low += 1
            }
            // One row further back than the window, so rows a second apart are compared
            // with the row before them.
            var lowest = throttle
            for other in max(low - 1, 0)..<index {
                if let earlier = throttles[other] {
                    lowest = min(lowest, earlier)
                }
            }
            out[index - leadIn.count] = throttle - lowest <= throttleRise
        }
        return out
    }

    private static func widen(_ range: PullRange?, _ value: Double?) -> PullRange? {
        guard let value = value else { return range }
        return range?.including(value) ?? PullRange(lowest: value, highest: value)
    }

    /// Upshifts from the commanded gear going up. The gear is read about once a second, so
    /// the shift itself is placed at the engine speed's peak in the time before the
    /// reading changed.
    static func gearShifts(values: [[String: Double]], times: [TimeInterval]) -> [PullShift] {
        var shifts: [PullShift] = []
        var previousGear: Int?
        var floor = 0
        for index in values.indices {
            guard let raw = values[index]["gear_commanded"] else { continue }
            let gear = Int(raw.rounded())
            defer { previousGear = gear }
            guard let before = previousGear, gear > before else {
                if let before = previousGear, gear != before {
                    floor = index
                }
                continue
            }
            var peak: Int?
            for candidate in Swift.max(floor, 0)...index where times[index] - times[candidate] <= gearLag {
                guard let rpm = values[candidate]["rpm"] else { continue }
                if let best = peak, let bestRPM = values[best]["rpm"], bestRPM >= rpm { continue }
                peak = candidate
            }
            if let peak = peak, let rpm = values[peak]["rpm"] {
                shifts.append(PullShift(fromGear: before, toGear: gear, at: times[peak], rpmBefore: rpm))
            }
            floor = index
        }
        return shifts
    }

    /// Upshifts found from engine speed alone: a fall of `shiftDrop` or more within
    /// `shiftWindow` (or a little over one row, where rows are further apart).
    static func speedShifts(values: [[String: Double]], times: [TimeInterval], rowInterval: TimeInterval) -> [PullShift] {
        let window = max(shiftWindow, rowInterval * 1.2)
        var shifts: [PullShift] = []
        var index = 0
        while index < values.count {
            guard let rpm = values[index]["rpm"] else {
                index += 1
                continue
            }
            var drop: Int?
            var ahead = index + 1
            while ahead < values.count && times[ahead] - times[index] <= window {
                if let later = values[ahead]["rpm"], later <= rpm * (1 - shiftDrop) {
                    drop = ahead
                    break
                }
                ahead += 1
            }
            guard let found = drop else {
                index += 1
                continue
            }
            // The peak: the highest engine speed in the second before the drop.
            var peak = index
            var back = index
            while back >= 0 && times[found] - times[back] <= 1.0 + window {
                if let candidate = values[back]["rpm"], candidate > (values[peak]["rpm"] ?? 0) {
                    peak = back
                }
                back -= 1
            }
            var forward = index
            while forward < found {
                if let candidate = values[forward]["rpm"], candidate > (values[peak]["rpm"] ?? 0) {
                    peak = forward
                }
                forward += 1
            }
            shifts.append(PullShift(fromGear: nil, toGear: nil, at: times[peak], rpmBefore: values[peak]["rpm"] ?? rpm))

            // Past the bottom of the fall, so one shift is not found twice.
            var bottom = found
            while bottom + 1 < values.count,
                  let next = values[bottom + 1]["rpm"], let here = values[bottom]["rpm"], next <= here {
                bottom += 1
            }
            index = bottom + 1
        }
        return shifts
    }
}
