import Foundation

extension DriveSummary {

    /// What a summary is made from besides the recording itself.
    public struct Inputs: Sendable {
        /// The recording's name: its CSV's file name without the extension.
        public var name: String
        /// The GPS track recorded beside it. Empty when there is none.
        public var track: [RecordedFix]
        /// The marks made while it was recorded.
        public var marks: [DriveMark]
        /// The pedal's two readings, as Settings has them.
        public var pedal: PedalRange
        /// The fuel correction, as Settings has it.
        public var fuelCorrection: Double

        public init(name: String, track: [RecordedFix] = [], marks: [DriveMark] = [],
                    pedal: PedalRange = .standard, fuelCorrection: Double = 1) {
            self.name = name
            self.track = track
            self.marks = marks
            self.pedal = pedal
            self.fuelCorrection = fuelCorrection
        }
    }

    // MARK: Thresholds

    /// Less fuel than this, US gallons, is too little to divide by: mpg is left out.
    static let minimumGallons = 0.01
    /// A place on the fuel trim map is out of range when its average trim is this far
    /// from zero, percent, either way. The engine computer's own learning keeps a healthy
    /// engine's trims within about 5%, and Toyota's fault for a mixture too lean or too
    /// rich comes at about 25% total; 10% is well past the first and well short of the
    /// second, so something worth a look.
    static let trimOutOfRangePercent = 10.0
    /// ...resting on at least this many seconds of driving there: a moment or two in a
    /// cell is a transient, not where the trim sits.
    static let trimOutOfRangeSeconds = 10.0
    /// The most places on the map listed.
    static let trimOutOfRangeLimit = 5
    /// A half minute of the sidecar's timing is a slow stretch when this share or more of
    /// its reads were slow ones (see `CaptureTimingLog.slowRead`). It is judged by its own
    /// reads and not against the rest of the recording, because the truck's first logs
    /// spent more time slow than fast: measured against their own usual pace, nothing in
    /// them would have counted. On those logs a half minute at full pace has under 2% of
    /// its reads slow, and one at half pace has 20% or more.
    static let slowReadShare = 0.15
    /// A half minute shorter than this (the recording's last) is too short to judge.
    static let shortestTimedStretch = 5.0

    /// The values `extremes` lists, in its order. Boost is worked out; the rest are read.
    static let extremeFields = [
        "rpm", "speed", BoostEstimate.field.name, "coolant", "iat", "atf_temp", "battery", "cat_temp_1", "cat_temp_2",
        "knock_feedback",
    ]
    /// The values `traces` draws, in its order.
    static let traceFields = ["speed", "rpm", BoostEstimate.field.name, "iat", "atf_temp"]

    // MARK: Making one

    /// Summarises a recording already read.
    ///
    /// Each row is decoded once, carrying each value until it is read again as the
    /// recording itself does. Time between rows is given to the row before: its speed,
    /// engine speed, gear and lock-up are what was current over it. Distance is the
    /// truck's speed by the trapezoid rule, with no step counted as longer than
    /// `TripComputer.longestGap`, so a paused recording adds no distance across its gap;
    /// the time across the gap still counts as moving, idle or off.
    public static func make(reading: CaptureReading, rules: Rules, inputs: Inputs) -> DriveSummary {
        let rows = reading.rows
        var summary = DriveSummary(name: inputs.name, seconds: rounded(reading.duration, 1), rows: rows.count)
        summary.rowsPerSecond = rounded(summary.rowsPerSecond, 1)
        summary.blocks = reading.blocks
        if let meta = reading.meta {
            summary.started = meta.started
            summary.madeBy = meta.run.go
            summary.stoppedBy = meta.error
            summary.finishedCleanly = meta.finished != nil
            summary.paced = meta.pace != nil
        }
        summary.pedalReleased = inputs.pedal.released
        summary.pedalFloored = inputs.pedal.floored
        summary.fuelCorrection = inputs.fuelCorrection
        summary.marks = inputs.marks.map { rounded($0.elapsed, 1) }
        summary.timing = timing(reading.meta?.timing)
        guard !rows.isEmpty else { return summary }

        // Each field with the block it is read from, worked out once.
        let decoders: [(name: String, key: String, field: Field)] = rules.fields.compactMap { field in
            guard let key = Poll(key: field.poll)?.key else { return nil }
            return (field.name, key, field)
        }
        let watched = Set(extremeFields + traceFields)

        var carried: [String: Double] = [:]
        var times: [Double] = []
        var series: [String: [Double?]] = [:]
        for name in watched {
            series[name] = []
        }
        var throttles: [[String: Double]] = []
        // What the misfire list says the truck was doing: load, and the gear while the
        // engine ran. Speed, engine speed and boost come from `series`.
        var loads: [Double?] = []
        var runningGears: [Int?] = []
        times.reserveCapacity(rows.count)
        throttles.reserveCapacity(rows.count)
        loads.reserveCapacity(rows.count)
        runningGears.reserveCapacity(rows.count)

        var trip = TripComputer(started: Date(timeIntervalSinceReferenceDate: 0))
        var trimMap = TrimMap()
        var previousRow: [String: Double] = [:]

        var miles = 0.0
        var sawSpeed = false
        var sawEngine = false
        var sawAirflow = false
        var moving = 0.0
        var movingCapped = 0.0
        var idle = 0.0
        var engineOff = 0.0
        var gearSeconds: [Int: Double] = [:]
        var lockupSeconds = 0.0
        var sawLockup = false
        var modeSeconds: [DriveMode: Double] = [:]

        // The state over the time since the row before.
        var lastSpeed: Double?
        var lastRunning = false
        var lastGear: Int?
        var lastLockup: Double?
        var lastMode: DriveMode?
        var lastTime = 0.0

        for (index, row) in rows.enumerated() {
            var values: [String: Double] = [:]
            for decoder in decoders {
                if let reply = row.replies[decoder.key], let value = decoder.field.extract(reply) {
                    values[decoder.name] = value
                }
            }
            for (name, value) in values {
                carried[name] = value
            }
            let time = row.elapsed
            let speed = carried["speed"]
            let rpm = carried["rpm"]
            let running = (rpm ?? 0) >= FuelEconomy.runningRPM
            sawSpeed = sawSpeed || speed != nil
            sawEngine = sawEngine || rpm != nil
            sawAirflow = sawAirflow || carried["maf"] != nil

            // The time up to this row: for the first, from the start, at its own state.
            if index == 0 {
                lastSpeed = speed
                lastRunning = running
                lastGear = carried["gear_commanded"].map { Int($0.rounded()) }
                lastLockup = carried["lockup"]
                lastMode = DriveMode(values: carried)
            }
            let seconds = max(time - lastTime, 0)
            let capped = min(seconds, TripComputer.longestGap)
            var isMoving = (lastSpeed ?? 0) > 0
            if index > 0, let before = lastSpeed, let now = speed {
                let mean = (before + now) / 2
                isMoving = mean > 0
                miles += mean / FuelEconomy.kilometresPerMile * capped / 3600
            }
            if isMoving {
                moving += seconds
                movingCapped += capped
            } else if lastRunning {
                idle += seconds
            } else {
                engineOff += seconds
            }
            // With the engine stopped the commanded gear still reads (1st, in Park), but
            // the truck is not in any gear worth counting.
            if lastRunning, let gear = lastGear, gear >= 1 {
                gearSeconds[gear, default: 0] += seconds
            }
            if let lockup = lastLockup {
                sawLockup = true
                if lockup >= 0.5 {
                    lockupSeconds += seconds
                }
            }
            if let mode = lastMode {
                modeSeconds[mode, default: 0] += seconds
            }
            if index > 0 {
                // As `TrimMap(reading:rules:)` does: each row stands for the time to the next.
                trimMap.add(values: previousRow, seconds: min(seconds, TrimMap.longestStep))
            }

            // Fuel exactly as the Trip screen adds it up.
            if let speed = speed {
                let grams = FuelEconomy.gramsPerSecond(from: carried, correction: inputs.fuelCorrection)
                trip.add(TripComputer.Sample(
                    time: Date(timeIntervalSinceReferenceDate: time),
                    speedKmh: speed,
                    gallonsPerHour: grams.map { FuelEconomy.gallonsPerHour(gramsPerSecond: $0) },
                    engineRunning: running
                ))
            }

            times.append(time)
            throttles.append(carried["throttle"].map { ["throttle": $0] } ?? [:])
            loads.append(carried["load"])
            runningGears.append(running ? carried["gear_commanded"].map { Int($0.rounded()) } : nil)
            let live = ModelledValues.areLive(in: carried)
            for name in watched {
                var value: Double?
                if name == BoostEstimate.field.name {
                    value = running ? BoostEstimate.boost(from: carried) : nil
                } else if ModelledValues.names.contains(name) {
                    value = live ? carried[name] : nil
                } else {
                    value = carried[name]
                }
                series[name]?.append(value)
            }

            previousRow = values
            lastTime = time
            lastSpeed = speed
            lastRunning = running
            lastGear = carried["gear_commanded"].map { Int($0.rounded()) }
            lastLockup = carried["lockup"]
            lastMode = DriveMode(values: carried)
        }

        // No boost is taken from a row while the throttle is still opening, by the same
        // rule as the pulls' (see `PullFinder.settleSeconds`).
        let settled = PullFinder.settled(values: throttles, times: times)
        if let raw = series[BoostEstimate.field.name] {
            series[BoostEstimate.field.name] = zip(raw, settled).map { value, isSettled in isSettled ? value : nil }
        }

        // Distance and time.
        if sawSpeed {
            summary.miles = rounded(miles, 2)
            if movingCapped > 0 {
                summary.movingMph = rounded(miles / (movingCapped / 3600), 1)
            }
        }
        if sawSpeed || sawEngine {
            summary.movingSeconds = rounded(moving, 1)
            summary.idleSeconds = rounded(idle, 1)
            summary.engineOffSeconds = rounded(engineOff, 1)
        }
        summary.gpsMiles = DriveSummaryGPS.miles(inputs.track).map { rounded($0, 2) }
        summary.speedOverGPS = DriveSummaryGPS.speedRatio(inputs.track, times: times, speeds: series["speed"] ?? [])
            .map { rounded($0, 3) }

        // Fuel.
        if sawAirflow && sawSpeed {
            summary.gallons = rounded(trip.gallons, 2)
            if trip.gallons >= minimumGallons, let mpg = trip.averageMPG {
                summary.mpg = rounded(mpg, 1)
            }
        }

        // Lowest and highest.
        let units = Dictionary(rules.fields.map { ($0.name, $0.unit) }, uniquingKeysWith: { first, _ in first })
        for name in extremeFields {
            let isBoost = name == BoostEstimate.field.name
            guard let values = series[name], isBoost || units[name] != nil else { continue }
            let unit = isBoost ? BoostEstimate.field.unit : units[name] ?? nil
            if let extreme = extreme(
                field: name, values: values, times: times, unit: unit,
                isEstimate: isBoost || ModelledValues.names.contains(name)
            ) {
                summary.topMph = name == "speed" ? extreme.highest : summary.topMph
                summary.extremes.append(extreme)
            }
        }

        // Fuel trims.
        summary.trims = trims(trimMap)
        summary.trimsOutOfRange = trimsOutOfRange(trimMap)

        // Pulls.
        summary.pulls = PullFinder.reports(
            in: reading, rules: rules, fuelCorrection: inputs.fuelCorrection, pedal: inputs.pedal
        ).map(pull)

        // Gears.
        summary.gears = gearSeconds.keys.sorted().map { gear in
            GearTime(gear: gear, seconds: rounded(gearSeconds[gear] ?? 0, 1))
        }
        summary.lockupSeconds = sawLockup ? rounded(lockupSeconds, 1) : nil
        if !modeSeconds.isEmpty {
            // Every mode the recording was in, even for a moment; one it never saw is left out.
            summary.driveModes = DriveMode.allCases.compactMap { (mode: DriveMode) -> ModeTime? in
                guard let seconds = modeSeconds[mode] else { return nil }
                return ModeTime(mode: mode, seconds: rounded(seconds, 1))
            }
        }

        // Switches.
        summary.switches = DriveSummarySwitches.scan(reading, rules: rules, reads: FreshReads.count(reading, rules: rules))

        // Misfires.
        summary.misfires = DriveSummaryMisfires.misfires(in: reading, rules: rules, conditions: .init(
            speed: series["speed"] ?? [], rpm: series["rpm"] ?? [], load: loads, gear: runningGears,
            boost: series[BoostEstimate.field.name] ?? []
        ))

        // Traces.
        if let layout = DriveSummaryTraces.layout(seconds: reading.duration) {
            for name in traceFields {
                let isBoost = name == BoostEstimate.field.name
                guard let values = series[name], values.contains(where: { $0 != nil }),
                      isBoost || units[name] != nil else { continue }
                let unit = isBoost ? BoostEstimate.field.unit : units[name] ?? nil
                let shownUnit = ImperialUnits.convert(0, unit: unit).unit
                let shown = values.map { value in value.map { ImperialUnits.convert($0, unit: unit).value } }
                summary.traces.append(Trace(
                    field: name,
                    title: DriveSummaryTitles.title(for: name),
                    unit: shownUnit,
                    step: rounded(layout.step, 3),
                    values: DriveSummaryTraces.values(
                        times: times, values: shown, step: layout.step, count: layout.count,
                        decimals: decimals(for: shownUnit)
                    )
                ))
            }
        }
        return summary
    }

    /// Reads the recording at `csv` with what lies beside it (its sidecar, GPS track and
    /// marks) and summarises it.
    public static func make(csv: URL, rules: Rules, pedal: PedalRange = .standard,
                            fuelCorrection: Double = 1) throws -> DriveSummary {
        let reading = try CaptureReading.load(csv: csv, sidecar: CaptureWriter.sidecar(of: csv))
        let name = csv.deletingPathExtension().lastPathComponent
        let track = (try? TrackReader.load(TrackLogFormat.url(beside: csv, kind: .gps))) ?? []
        let marks = (try? MarkReader.load(MarkLogFormat.url(beside: csv))) ?? []
        let inputs = Inputs(name: name, track: track, marks: marks, pedal: pedal, fuelCorrection: fuelCorrection)
        return make(reading: reading, rules: rules, inputs: inputs)
    }

    // MARK: Parts

    /// `value` to `places` decimals, so the saved file is tidy and stable.
    static func rounded(_ value: Double, _ places: Int) -> Double {
        let factor = pow(10, Double(places))
        let out = (value * factor).rounded() / factor
        // No "-0" in the file.
        return out == 0 ? 0 : out
    }

    /// The decimals a value is kept to in its shown unit.
    static func decimals(for unit: String) -> Int {
        switch unit {
        case "rpm", "°F": return 0
        case "V": return 2
        default: return 1
        }
    }

    /// The lowest and highest of one value, in the unit shown, or nil if never read.
    static func extreme(field: String, values: [Double?], times: [Double], unit: String?,
                        isEstimate: Bool) -> Extreme? {
        var low: (value: Double, at: Double)?
        var high: (value: Double, at: Double)?
        for (index, value) in values.enumerated() {
            guard let value = value, value.isFinite else { continue }
            if value < (low?.value ?? .infinity) {
                low = (value, times[index])
            }
            if value > (high?.value ?? -.infinity) {
                high = (value, times[index])
            }
        }
        guard let lowest = low, let highest = high else { return nil }
        let shownLow = ImperialUnits.convert(lowest.value, unit: unit)
        let shownHigh = ImperialUnits.convert(highest.value, unit: unit)
        let places = decimals(for: shownHigh.unit)
        let top = rounded(shownHigh.value, places)
        return Extreme(
            field: field,
            title: DriveSummaryTitles.title(for: field),
            unit: shownHigh.unit,
            lowest: rounded(shownLow.value, places),
            highest: top,
            lowestAt: rounded(lowest.at, 1),
            highestAt: rounded(highest.at, 1),
            isEstimate: isEstimate,
            level: level(GaugeLimits.level(field: field, shown: top))
        )
    }

    static func level(_ gauge: GaugeLevel) -> Level {
        switch gauge {
        case .normal: return .normal
        case .caution: return .caution
        case .danger: return .danger
        }
    }

    /// Each bank's long and then short trim over the whole drive.
    static func trims(_ map: TrimMap) -> [Trim] {
        var out: [Trim] = []
        for kind in [Trim.Kind.long, .short] {
            for (number, bank) in [(1, TrimMap.Bank.one), (2, .two)] {
                guard let average = map.overall(bank: bank, kind: kind == .long ? .long : .short) else { continue }
                out.append(Trim(bank: number, kind: kind, percent: rounded(average.percent, 1),
                                seconds: rounded(average.seconds, 1)))
            }
        }
        return out
    }

    /// The places on the map where a bank's long or short trim sat out of range (see
    /// `trimOutOfRangePercent`), worst first.
    static func trimsOutOfRange(_ map: TrimMap) -> [Trim] {
        var out: [Trim] = []
        for row in 0..<TrimMap.rowCount {
            for column in 0..<TrimMap.columnCount {
                let place = TrimMap.Place(column: column, row: row)
                for kind in [Trim.Kind.long, .short] {
                    for (number, bank) in [(1, TrimMap.Bank.one), (2, .two)] {
                        guard let average = map.average(at: place, bank: bank, kind: kind == .long ? .long : .short),
                              abs(average.percent) >= trimOutOfRangePercent,
                              average.seconds >= trimOutOfRangeSeconds else { continue }
                        out.append(Trim(
                            bank: number, kind: kind, percent: rounded(average.percent, 1),
                            seconds: rounded(average.seconds, 1),
                            rpm: TrimMap.rpmText(column: column), load: TrimMap.loadText(row: row)
                        ))
                    }
                }
            }
        }
        // Worst first; ties in the map's order, so the list is the same each time.
        let ranked = out.enumerated().sorted { a, b in
            abs(a.element.percent) != abs(b.element.percent)
                ? abs(a.element.percent) > abs(b.element.percent)
                : a.offset < b.offset
        }
        return ranked.prefix(trimOutOfRangeLimit).map(\.element)
    }

    /// A pull report cut down and put in imperial.
    static func pull(_ report: PullReport) -> Pull {
        var pull = Pull(start: rounded(report.start, 1), seconds: rounded(report.duration, 1))
        func shown(_ value: Double?, _ kind: PullFormat.Kind, _ places: Int) -> Double? {
            value.map { rounded(kind.imperial($0), places) }
        }
        pull.mphStart = shown(report.speedStart, .speed, 1)
        pull.mphEnd = shown(report.speedEnd, .speed, 1)
        pull.rpmLowest = shown(report.rpmLowest, .rpm, 0)
        pull.rpmHighest = shown(report.rpmHighest, .rpm, 0)
        pull.peakBoostPsi = shown(report.peakBoost, .boost, 1)
        pull.peakBoostRPM = shown(report.peakBoostRPM, .rpm, 0)
        pull.peakPowerHp = shown(report.peakPower, .horsepower, 0)
        pull.peakTorqueLbFt = shown(report.peakTorque, .torque, 0)
        pull.advanceLowest = shown(report.advance?.lowest, .degrees, 1)
        pull.advanceHighest = shown(report.advance?.highest, .degrees, 1)
        pull.intakeRiseF = shown(report.intakeRise, .temperatureChange, 1)
        pull.shifts = report.shifts.count
        pull.isCoarse = report.isCoarse
        return pull
    }

    /// The sidecar's timing, with its slow stretches (see `slowReadShare`). Nil without any.
    static func timing(_ entries: [CaptureTiming]?) -> Timing? {
        guard let entries = entries, !entries.isEmpty else { return nil }
        let seconds = entries.reduce(0) { $0 + $1.seconds }
        let reads = entries.reduce(0) { $0 + $1.reads }
        guard seconds > 0 else { return nil }

        var stretches: [SlowStretch] = []
        for entry in entries where entry.seconds >= shortestTimedStretch && entry.reads > 0 {
            guard Double(entry.slow) / Double(entry.reads) >= slowReadShare else { continue }
            stretches.append(SlowStretch(
                from: rounded(entry.from, 1),
                seconds: rounded(entry.seconds, 1),
                readsPerSecond: rounded(Double(entry.reads) / entry.seconds, 1),
                adapterSeconds: rounded(entry.adapter, 1),
                appSeconds: rounded(entry.app, 1),
                pausedSeconds: rounded(entry.paused, 1)
            ))
        }
        return Timing(
            readsPerSecond: rounded(Double(reads) / seconds, 1),
            slowSeconds: rounded(stretches.reduce(0) { $0 + $1.seconds }, 1),
            slowStretches: stretches
        )
    }
}
