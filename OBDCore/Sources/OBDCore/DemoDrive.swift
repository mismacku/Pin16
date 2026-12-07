import Foundation

/// A drive for the demo adapter to play, so that the screens which need a truck that is
/// moving (a pull's report, a map of fuel trims, a trend line) have something to show
/// without one.
///
/// It is a loop of forty seconds: a steady cruise in fourth, a kick-down and a
/// full-throttle pull through second and third, a lift, and the coast back down to the
/// cruise. The numbers are made up to be plausible for the truck. None is a measurement,
/// and they only ever stand in for the demo's own values.
public enum DemoDrive {

    /// The loop's length, in seconds.
    public static let loopSeconds = 40.0

    /// Miles an hour for each thousand rpm in each gear, with the converter locked.
    static let mphPerThousand: [Int: Double] = [1: 6.2, 2: 10.74, 3: 15.65, 4: 21.9, 5: 30.6]

    /// When the pedal goes down and when it comes back up, in seconds into the loop.
    public static let pullStart = 8.0
    public static let pullEnd = 16.8

    /// Each gear change of the loop: when, and the gear from then on.
    static let gearChanges: [(at: Double, gear: Int)] = [(0, 4), (8.3, 2), (11.4, 3), (17.5, 5), (34, 4)]
    /// How long the engine takes to settle at the new gear's speed.
    static let shiftSeconds = 0.5

    /// How one made-up drive differs from another, so that two of them can be told apart
    /// side by side: a pull on a cool morning against one on a hot afternoon, say.
    public struct Tune: Equatable, Sendable {
        /// Multiplies the boost the pull makes.
        public var boostScale: Double
        /// Intake air temperature at the cruise, in °C.
        public var intakeStart: Double
        /// Added to the ignition advance at full throttle, in degrees.
        public var advanceOffset: Double

        public init(boostScale: Double = 1, intakeStart: Double = 30, advanceOffset: Double = 0) {
            self.boostScale = boostScale
            self.intakeStart = intakeStart
            self.advanceOffset = advanceOffset
        }

        public static let standard = Tune()
        /// A hot day: warmer air, a little less boost, a little less timing.
        public static let hotDay = Tune(boostScale: 0.9, intakeStart: 41, advanceOffset: -2)
    }

    /// The drive's values at one moment, by field name, in the rules file's own units.
    public static func values(at seconds: TimeInterval, tune: Tune = .standard) -> [String: Double] {
        var t = seconds.truncatingRemainder(dividingBy: loopSeconds)
        if t < 0 { t += loopSeconds }

        // Road speed, in miles an hour.
        let mph: Double
        switch t {
        case ..<8.9: mph = 45
        case ..<11.4: mph = ramp(t, 8.9, 11.4, 45, 58)
        case ..<11.8: mph = ramp(t, 11.4, 11.8, 58, 59)
        case ..<16.8: mph = ramp(t, 11.8, 16.8, 59, 83)
        case ..<17.3: mph = 83
        case ..<34: mph = ramp(t, 17.3, 34, 83, 45)
        default: mph = 45
        }

        // The gear, and the engine speed that goes with it, eased over each change.
        var index = 0
        for (place, change) in gearChanges.enumerated() where t >= change.at {
            index = place
        }
        let gear = gearChanges[index].gear
        var rpm = mph / (mphPerThousand[gear] ?? 21.9) * 1000
        if index > 0 {
            let before = mph / (mphPerThousand[gearChanges[index - 1].gear] ?? 21.9) * 1000
            rpm = ramp(t, gearChanges[index].at, gearChanges[index].at + shiftSeconds, before, rpm)
        }

        // The pedal, in percent of its travel, and how far towards full throttle the
        // engine is.
        let pedal: Double
        switch t {
        case ..<pullStart: pedal = 14
        case ..<8.3: pedal = ramp(t, pullStart, 8.3, 14, 100)
        case ..<pullEnd: pedal = 100
        case ..<17.1: pedal = ramp(t, pullEnd, 17.1, 100, 0)
        case ..<33: pedal = 0
        case ..<34: pedal = ramp(t, 33, 34, 0, 14)
        default: pedal = 14
        }
        let open = min(max((pedal - 30) / 60, 0), 1)

        // Manifold pressure: vacuum at part throttle, and at full throttle the boost a
        // centrifugal blower makes, which climbs with engine speed.
        let barometer = 81.0
        let rise = min(max((rpm - 3000) / 2400, 0), 1)
        let boostPsi = (0.4 + 6.8 * pow(rise, 1.7)) * tune.boostScale
        let wideOpen = barometer + boostPsi * 6.894757
        let partThrottle = 24 + 0.9 * pedal
        let manifold = (1 - open) * partThrottle + open * wideOpen

        // Heat soaks in over the pull and goes again on the way down.
        let heat = t < pullEnd ? ramp(t, 8.3, pullEnd, 0, 1) : ramp(t, pullEnd, 36, 1, 0)
        let intake = tune.intakeStart + 16 * heat

        // The airflow that the boost estimate turns back into that manifold pressure.
        let litresPerSecond = rpm / 60 * BoostEstimate.displacement / 2 * BoostEstimate.volumetricEfficiency
        let airflow = manifold * BoostEstimate.molarMassOfAir * litresPerSecond
            / (BoostEstimate.gasConstant * (intake + 273.15))

        // Closed loop at part throttle: the short trim hunts either side of the long one.
        // Open loop at full throttle and with the fuel cut on the overrun: it sits at zero.
        let closedLoop = pedal > 5 && pedal < 60
        let throttle = 17.6 + 0.634 * pedal
        // Locked in the top two gears off the throttle, a second after the gear is in.
        // The loop starts in the gear it ended in, so there is no change at its start.
        let isSettled = index == 0 || t - gearChanges[index].at >= 1
        let isLocked = (gear == 4 || gear == 5) && pedal < 50 && isSettled

        return [
            "rpm": rpm,
            "speed": mph * 1.609344,
            // The sensor's own reading, which does not run from 0 to 100.
            "accel_pedal": PedalRange.standard.reading(atTravel: pedal),
            "throttle": throttle,
            "throttle_rel": throttle - 17.6,
            "load": min(100, manifold / barometer * 78),
            "maf": airflow,
            "iat": intake,
            "coolant": 90 + 5 * heat,
            "atf_temp": 76 + 6 * heat,
            "advance": (1 - open) * (pedal > 5 ? 34 : 22)
                + open * (10 + tune.advanceOffset + 8 * min(max((rpm - 3500) / 1900, 0), 1)),
            "trim_b1": open >= 1 ? 2.3 : (pedal > 5 ? -3.9 : -1.6),
            "trim_b2": open >= 1 ? 1.6 : (pedal > 5 ? -4.7 : -2.3),
            "short_trim_b1": closedLoop ? 2.3 * sin(2 * Double.pi * t / 1.7) : 0,
            "short_trim_b2": closedLoop ? 2.0 * sin(2 * Double.pi * t / 2.1 + 1) : 0,
            "gear_commanded": Double(gear),
            "lockup": isLocked ? 1 : 0,
        ]
    }

    /// The demo's captured blocks with the drive's values written over the fields the
    /// rules know: reply data by block key, each starting with the echoed block id.
    public static func blocks(at seconds: TimeInterval, rules: Rules, tune: Tune = .standard) -> [String: [UInt8]] {
        let values = values(at: seconds, tune: tune)
        var out: [String: [UInt8]] = [:]
        for (key, hex) in DemoAdapter.capturedBlocks.merging(DemoAdapter.madeUpBlocks, uniquingKeysWith: { (captured: String, _: String) in captured }) {
            guard var reply = DemoAdapter.bytes(fromHex: hex) else { continue }
            var changed = false
            for field in rules.fields where Poll(key: field.poll)?.key == key {
                if let value = values[field.name] {
                    field.put(value, into: &reply)
                    changed = true
                }
            }
            if changed {
                out[key] = reply
            }
        }
        return out
    }

    /// `from` at `start`, `to` at `end`, a straight line between and level outside.
    static func ramp(_ t: Double, _ start: Double, _ end: Double, _ from: Double, _ to: Double) -> Double {
        guard end > start else { return to }
        let share = min(max((t - start) / (end - start), 0), 1)
        return from + (to - from) * share
    }
}

extension Field {

    /// Puts a value into a block reply held in memory, where `extract` would read it
    /// back: the nearest raw number the field's width, sign and scale can hold. This is
    /// how the demo's made-up drive is given the shape of the truck's replies. Nothing
    /// here is sent anywhere.
    func put(_ value: Double, into reply: inout [UInt8]) {
        var w = width ?? 1
        if w == 0 { w = 1 }
        guard w >= 1, w <= 7, byteOffset >= 0, byteOffset + w <= reply.count, value.isFinite else { return }

        if let mask = mask {
            // A flag: its bits are set or cleared, and the byte's other flags are left.
            for place in 0..<w {
                let index = (bigEndian ?? false) ? byteOffset + w - 1 - place : byteOffset + place
                let bits = UInt8((mask >> UInt64(8 * place)) & 0xFF)
                reply[index] = value >= 0.5 ? reply[index] | bits : reply[index] & ~bits
            }
            return
        }

        var factor = scale ?? 1
        if factor == 0 { factor = 1 }
        let bits = Double(8 * w)
        let signed = isSigned ?? false
        let lowest = signed ? -pow(2, bits - 1) : 0
        let highest = signed ? pow(2, bits - 1) - 1 : pow(2, bits) - 1
        let number = min(max(((value - (add ?? 0)) / factor).rounded(), lowest), highest)

        var raw = UInt64(bitPattern: Int64(number)) & ((UInt64(1) << UInt64(8 * w)) - 1)
        for place in 0..<w {
            let index = (bigEndian ?? false) ? byteOffset + w - 1 - place : byteOffset + place
            reply[index] = UInt8(raw & 0xFF)
            raw >>= 8
        }
    }
}

extension DemoDrive {

    /// The drive as a recording of it would read back: the standard blocks, gathered at
    /// the engine block's pace as a real recording is (`CapturePace`), `readsPerSecond`
    /// reads a second for `seconds`, beginning `offset` seconds into the loop. For tests,
    /// and for screens shown from made-up data.
    public static func reading(
        seconds: TimeInterval,
        rules: Rules,
        startingAt offset: TimeInterval = 0,
        tune: Tune = .standard,
        readsPerSecond: Double = 14,
        started: Date = Date(timeIntervalSince1970: 1_796_000_000),
        timeZone: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current
    ) throws -> CaptureReading {
        let polls = CaptureGroups.polls(for: CaptureGroups.standard)
        let lead = CaptureGather.lead(for: polls, rules: rules)
        var gather = CaptureGather(polls: polls, lead: lead, rules: rules)

        var text = CaptureFormat.header(polls: polls)
        var samples = 0
        let reads = Int((seconds * readsPerSecond).rounded(.down))
        for read in 0..<max(reads, 0) {
            let elapsed = Double(read) / readsPerSecond
            let poll = gather.wanted
            let reply = blocks(at: offset + elapsed, rules: rules, tune: tune)[poll.key]
                ?? (DemoAdapter.block(poll.key) ?? DemoAdapter.capturedPIDs[poll.key])
                    .flatMap { DemoAdapter.bytes(fromHex: $0) }
            let asked = started.addingTimeInterval(elapsed)
            if let row = gather.take(reply, asked: asked, captureStarted: started) {
                text += CaptureFormat.line(row, polls: polls, timeZone: timeZone)
                samples += 1
            }
        }

        let run = CaptureRun(polls: polls, listName: "demo drive", tx: 0x7E0, rx: 0x7E8, out: "demo-drive.csv", madeBy: "Pin16 demo")
        var meta = CaptureMeta(run: run, polls: polls, started: CaptureFormat.timestamp(started, timeZone: timeZone), pace: lead)
        meta.finished = CaptureFormat.timestamp(started.addingTimeInterval(seconds), timeZone: timeZone)
        meta.samples = samples
        return try CaptureReading(csv: text, sidecar: try? meta.encoded())
    }
}
