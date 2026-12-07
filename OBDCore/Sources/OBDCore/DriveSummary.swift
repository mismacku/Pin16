import Foundation

/// The fixed numbers of one recording: what the drive did, in the units the screen shows.
///
/// It is made once from a recording (see `DriveSummary.make`), saved beside it as
/// `<name>.summary.json`, and read by the recording's page in the app, by the report tool
/// and by the report page, so all three show the same numbers.
///
/// Unlike the rest of OBDCore it holds imperial values, each named with its unit. It is
/// a digest for reading, by people and by programs that have never seen the rules file,
/// and a number that says what it is cannot be taken for another.
///
/// A value the recording cannot give is nil or an empty list, never zero. It holds no
/// coordinates, so a summary can be passed around without saying where the truck was.
public struct DriveSummary: Codable, Equatable, Sendable {

    /// Raised when what the numbers mean changes, so a summary made by an older version
    /// is made again instead of being shown.
    public static let currentVersion = 1

    /// The file beside a capture's CSV: `<name>.summary.json`.
    public static func url(beside csv: URL) -> URL {
        csv.deletingPathExtension().appendingPathExtension("summary.json")
    }

    // MARK: The recording

    public var version: Int
    /// The recording's name: its CSV's file name without the extension.
    public var name: String
    /// When it started, as its sidecar has it: "2026-12-05T13:40:02.512000-07:00".
    public var started: String?
    /// What made it, as its sidecar has it.
    public var madeBy: String?
    /// What stopped it, if not the owner.
    public var stoppedBy: String?
    /// False for a recording whose sidecar has no end: the app was closed or the phone
    /// died while it ran.
    public var finishedCleanly: Bool
    /// Its length, seconds.
    public var seconds: Double
    public var rows: Int
    public var rowsPerSecond: Double
    /// The blocks it recorded, as the CSV's columns name them. For programs; never shown.
    public var blocks: [String]
    /// True when rows were written at the engine block's pace (see `CapturePace`).
    public var paced: Bool

    // MARK: What it was worked out with

    /// The pedal's two readings the pulls were found with (see `PedalRange`).
    public var pedalReleased: Double
    public var pedalFloored: Double
    /// The fuel correction the fuel figures used.
    public var fuelCorrection: Double

    // MARK: Distance and time

    /// From the truck's own speed.
    public var miles: Double?
    /// Along the GPS track, when the recording has one.
    public var gpsMiles: Double?
    /// The truck's speed as a share of GPS speed while both were steady: 0.95 means the
    /// truck reads 5% low. Nil without a GPS track or enough steady driving.
    public var speedOverGPS: Double?
    public var movingSeconds: Double?
    /// Engine running, truck stopped.
    public var idleSeconds: Double?
    public var engineOffSeconds: Double?
    public var topMph: Double?
    /// Average speed while moving.
    public var movingMph: Double?

    // MARK: Fuel

    /// Estimated from airflow, as the Trip screen does.
    public var gallons: Double?
    public var mpg: Double?

    // MARK: The rest

    /// The lowest and highest of each value worth watching, in a fixed order.
    public var extremes: [Extreme]
    /// Each bank's average long and short fuel trim over the whole drive.
    public var trims: [Trim]
    /// The places on the fuel trim map (engine speed by load) where a trim sat well away
    /// from zero for long enough to mean something, worst first.
    public var trimsOutOfRange: [Trim]
    public var pulls: [Pull]
    /// Seconds in each gear, lowest gear first. Empty when the gear was not recorded.
    public var gears: [GearTime]
    /// Seconds with the torque converter locked. Nil when lock-up was not recorded.
    public var lockupSeconds: Double?
    /// Seconds in each drive mode the recording saw, in the order 2WD, 4H, 4L. Nil when
    /// the recording has no reading of it, or was summarised before this was kept.
    public var driveModes: [ModeTime]?
    /// The marks made during the recording, as seconds in.
    public var marks: [Double]
    /// Where the recording's time went. Nil for recordings made before that was kept.
    public var timing: Timing?
    /// Single bits that changed during the drive in bytes that behave like switches.
    /// They are unnamed on purpose: naming one is a decision for the rules file.
    public var switches: [SwitchBit]
    /// A few values across the whole drive, thinned for a small chart.
    public var traces: [Trace]
    /// What the misfire monitor counted (see `DriveSummaryMisfires`). Nil when the
    /// recording never read its blocks, or was summarised before this was kept.
    public var misfires: Misfires?

    /// A summary with nothing in it yet but what the recording is called and how long it
    /// is. `DriveSummary.make` fills in the rest.
    public init(name: String, seconds: Double, rows: Int) {
        version = Self.currentVersion
        self.name = name
        started = nil
        madeBy = nil
        stoppedBy = nil
        finishedCleanly = true
        self.seconds = seconds
        self.rows = rows
        rowsPerSecond = seconds > 0 ? Double(rows) / seconds : 0
        blocks = []
        paced = false
        pedalReleased = PedalRange.standard.released
        pedalFloored = PedalRange.standard.floored
        fuelCorrection = 1
        miles = nil
        gpsMiles = nil
        speedOverGPS = nil
        movingSeconds = nil
        idleSeconds = nil
        engineOffSeconds = nil
        topMph = nil
        movingMph = nil
        gallons = nil
        mpg = nil
        extremes = []
        trims = []
        trimsOutOfRange = []
        pulls = []
        gears = []
        lockupSeconds = nil
        driveModes = nil
        marks = []
        timing = nil
        switches = []
        traces = []
        misfires = nil
    }

    // MARK: Parts

    /// How a value stands against its limits (see `GaugeLimits`).
    public enum Level: String, Codable, Sendable {
        case normal
        case caution
        case danger
    }

    /// The lowest and highest one value reached.
    public struct Extreme: Codable, Equatable, Sendable, Identifiable {
        /// The value's name in the rules file ("coolant"), or "boost" for estimated
        /// boost. For programs; the screen shows `title`.
        public var field: String
        /// What the screen calls it: "Coolant".
        public var title: String
        /// The unit `lowest` and `highest` are in, as the screen writes it: "°F", "psi".
        public var unit: String
        public var lowest: Double
        public var highest: Double
        /// Seconds into the recording.
        public var lowestAt: Double
        public var highestAt: Double
        /// True when the value is worked out and not read, as boost is.
        public var isEstimate: Bool
        /// Where the highest stands against the limits in force when the summary was made.
        public var level: Level

        public var id: String { field }

        public init(field: String, title: String, unit: String, lowest: Double, highest: Double,
                    lowestAt: Double, highestAt: Double, isEstimate: Bool = false, level: Level = .normal) {
            self.field = field
            self.title = title
            self.unit = unit
            self.lowest = lowest
            self.highest = highest
            self.lowestAt = lowestAt
            self.highestAt = highestAt
            self.isEstimate = isEstimate
            self.level = level
        }
    }

    /// One fuel trim figure: a bank's average over the drive, or over one place on the
    /// fuel trim map.
    public struct Trim: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case long
            case short
        }

        /// 1 or 2.
        public var bank: Int
        public var kind: Kind
        /// Percent. Above zero the engine computer is adding fuel.
        public var percent: Double
        /// How long the figure rests on, seconds.
        public var seconds: Double
        /// The place on the map, in words as the fuel trim screen writes them. Both nil
        /// for an average over the whole drive.
        public var rpm: String?
        public var load: String?

        public init(bank: Int, kind: Kind, percent: Double, seconds: Double, rpm: String? = nil, load: String? = nil) {
            self.bank = bank
            self.kind = kind
            self.percent = percent
            self.seconds = seconds
            self.rpm = rpm
            self.load = load
        }
    }

    /// One full-throttle pull, cut down from `PullReport` and put in imperial.
    public struct Pull: Codable, Equatable, Sendable {
        /// Seconds into the recording when the pedal went down.
        public var start: Double
        public var seconds: Double
        public var mphStart: Double?
        public var mphEnd: Double?
        public var rpmLowest: Double?
        public var rpmHighest: Double?
        /// Estimated.
        public var peakBoostPsi: Double?
        public var peakBoostRPM: Double?
        /// Estimated.
        public var peakPowerHp: Double?
        /// Estimated.
        public var peakTorqueLbFt: Double?
        /// Ignition advance, degrees.
        public var advanceLowest: Double?
        public var advanceHighest: Double?
        /// How much the intake air warmed over the pull.
        public var intakeRiseF: Double?
        public var shifts: Int
        /// True when the rows were too far apart to catch a short peak.
        public var isCoarse: Bool

        public init(start: Double, seconds: Double) {
            self.start = start
            self.seconds = seconds
            mphStart = nil
            mphEnd = nil
            rpmLowest = nil
            rpmHighest = nil
            peakBoostPsi = nil
            peakBoostRPM = nil
            peakPowerHp = nil
            peakTorqueLbFt = nil
            advanceLowest = nil
            advanceHighest = nil
            intakeRiseF = nil
            shifts = 0
            isCoarse = false
        }
    }

    /// How long the transmission spent in one gear.
    public struct GearTime: Codable, Equatable, Sendable {
        public var gear: Int
        public var seconds: Double

        public init(gear: Int, seconds: Double) {
            self.gear = gear
            self.seconds = seconds
        }
    }

    /// How long the truck spent in one drive mode.
    public struct ModeTime: Codable, Equatable, Sendable {
        public var mode: DriveMode
        public var seconds: Double

        public init(mode: DriveMode, seconds: Double) {
            self.mode = mode
            self.seconds = seconds
        }
    }

    /// Where the recording's time went (see `CaptureTiming`).
    public struct Timing: Codable, Equatable, Sendable {
        /// Reads of the truck a second over the whole recording.
        public var readsPerSecond: Double
        /// The length of all the slow stretches together.
        public var slowSeconds: Double
        public var slowStretches: [SlowStretch]

        public init(readsPerSecond: Double, slowSeconds: Double, slowStretches: [SlowStretch]) {
            self.readsPerSecond = readsPerSecond
            self.slowSeconds = slowSeconds
            self.slowStretches = slowStretches
        }
    }

    /// A stretch where reads came much slower than the rest of the recording.
    public struct SlowStretch: Codable, Equatable, Sendable {
        /// Seconds into the recording.
        public var from: Double
        public var seconds: Double
        public var readsPerSecond: Double
        /// Of `seconds`, the time spent waiting for the adapter to answer...
        public var adapterSeconds: Double
        /// ...the time the app spent between reads...
        public var appSeconds: Double
        /// ...and the time reading was paused.
        public var pausedSeconds: Double

        public init(from: Double, seconds: Double, readsPerSecond: Double,
                    adapterSeconds: Double, appSeconds: Double, pausedSeconds: Double) {
            self.from = from
            self.seconds = seconds
            self.readsPerSecond = readsPerSecond
            self.adapterSeconds = adapterSeconds
            self.appSeconds = appSeconds
            self.pausedSeconds = pausedSeconds
        }
    }

    /// One bit that changed during the drive, by where it is and not by what it means.
    public struct SwitchBit: Codable, Equatable, Sendable {
        /// The block, as the CSV's column names it: "2125".
        public var block: String
        /// Which byte of the block's reply as the recording holds it, counting from 0:
        /// an index into `CaptureReadRow.replies[block]`.
        public var byte: Int
        /// The bit, as its value in the byte: 32 for 0x20.
        public var mask: Int
        /// True if the bit was set in the block's first read.
        public var onAtStart: Bool
        /// How many times it went from one state to the other.
        public var changes: Int
        /// Seconds into the recording of its first change.
        public var firstChangeAt: Double
        /// How long it was set, seconds.
        public var secondsOn: Double
        /// How many fresh reads of the block the recording holds, which is how finely
        /// the times above are known.
        public var reads: Int

        public init(block: String, byte: Int, mask: Int, onAtStart: Bool, changes: Int,
                    firstChangeAt: Double, secondsOn: Double, reads: Int) {
            self.block = block
            self.byte = byte
            self.mask = mask
            self.onAtStart = onAtStart
            self.changes = changes
            self.firstChangeAt = firstChangeAt
            self.secondsOn = secondsOn
            self.reads = reads
        }
    }

    /// One value across the whole drive, at even steps, for a small chart.
    public struct Trace: Codable, Equatable, Sendable, Identifiable {
        public var field: String
        public var title: String
        public var unit: String
        /// Seconds between one value and the next. The first is at zero.
        public var step: Double
        /// Nil where the recording has no reading near that moment.
        public var values: [Double?]

        public var id: String { field }

        public init(field: String, title: String, unit: String, step: Double, values: [Double?]) {
            self.field = field
            self.title = title
            self.unit = unit
            self.step = step
            self.values = values
        }
    }

    /// The misfire monitor's counts over one recording, as the engine computer kept them.
    ///
    /// The engine computer counts misfires from key-on and starts again at 0 at the next,
    /// so a count already above 0 on the recording's first read was counted before the
    /// recording began. A key-on usually ends a recording, but a stall and restart can
    /// stay inside one: a count that falls and stays down started again, and what was
    /// counted before is kept. A lone low read is a reply that cannot be trusted, and is
    /// passed over (see `DriveSummaryMisfires`).
    public struct Misfires: Codable, Equatable, Sendable {
        /// All cylinders, on the recording's first reads: the misfires counted before the
        /// recording began. The lower of the all-cylinder count and the six cylinders'
        /// together, which are read at different moments.
        public var atStart: Int
        /// All cylinders, on the recording's last reads, with anything counted before the
        /// count started again within the recording. The higher of the all-cylinder count
        /// and the cylinders' together.
        public var atEnd: Int
        /// The engine computer's own average count over its last ten driving cycles, all
        /// cylinders, on the last read. Nil when it was not read.
        public var tenDriveAverage: Int?
        /// Cylinders 1 to 6 in order, each one the recording read.
        public var cylinders: [Cylinder]
        /// Every rise during the recording, oldest first.
        public var added: [Added]

        /// The misfires counted while the recording ran.
        public var during: Int { max(atEnd - atStart, 0) }

        public init(atStart: Int, atEnd: Int, tenDriveAverage: Int? = nil,
                    cylinders: [Cylinder] = [], added: [Added] = []) {
            self.atStart = atStart
            self.atEnd = atEnd
            self.tenDriveAverage = tenDriveAverage
            self.cylinders = cylinders
            self.added = added
        }

        /// One cylinder's counts, as `Misfires` has them for all of them together.
        public struct Cylinder: Codable, Equatable, Sendable {
            /// 1 to 6.
            public var number: Int
            public var atStart: Int
            public var atEnd: Int
            public var tenDriveAverage: Int?

            /// The misfires counted on it while the recording ran.
            public var during: Int { max(atEnd - atStart, 0) }

            public init(number: Int, atStart: Int, atEnd: Int, tenDriveAverage: Int? = nil) {
                self.number = number
                self.atStart = atStart
                self.atEnd = atEnd
                self.tenDriveAverage = tenDriveAverage
            }
        }

        /// One rise of a count during the recording, and what the truck was doing while
        /// it could have happened. A block is read only every few seconds, so a misfire
        /// is known only to have come between two reads: after `since` and by `seconds`.
        public struct Added: Codable, Equatable, Sendable {
            /// 1 to 6, or 0 for a rise seen in the all-cylinder count and in no cylinder's
            /// (when the cylinders' blocks were not read, say).
            public var cylinder: Int
            /// By how many the count rose.
            public var count: Int
            /// Seconds into the recording of the read that showed the rise.
            public var seconds: Double
            /// Seconds into the recording of the read before it.
            public var since: Double
            /// The truck's speed over the time between the two reads.
            public var mphLowest: Double?
            public var mphHighest: Double?
            public var rpmLowest: Double?
            public var rpmHighest: Double?
            /// Calculated load, percent.
            public var loadHighest: Double?
            /// The commanded gears seen with the engine running, in order, each once.
            /// Empty when the gear was not recorded.
            public var gears: [Int]
            /// Estimated.
            public var boostHighestPsi: Double?

            public init(cylinder: Int, count: Int, seconds: Double, since: Double) {
                self.cylinder = cylinder
                self.count = count
                self.seconds = seconds
                self.since = since
                mphLowest = nil
                mphHighest = nil
                rpmLowest = nil
                rpmHighest = nil
                loadHighest = nil
                gears = []
                boostHighestPsi = nil
            }
        }
    }

    // MARK: The file

    public init(data: Data) throws {
        self = try JSONDecoder().decode(DriveSummary.self, from: data)
    }

    /// As it is saved: one key to a line, in a fixed order, so two summaries can be
    /// compared as text.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }

    /// The summary saved beside a capture, or nil if there is none, it cannot be read, or
    /// it was made by an older version and should be made again.
    public static func saved(beside csv: URL) -> DriveSummary? {
        guard let data = try? Data(contentsOf: url(beside: csv)),
              let summary = try? DriveSummary(data: data),
              summary.version == currentVersion else { return nil }
        return summary
    }

    /// Saves it beside a capture, replacing one already there.
    public func save(beside csv: URL) throws {
        try encoded().write(to: Self.url(beside: csv), options: .atomic)
    }
}

extension DriveSummary {

    /// A made-up summary of a half-hour drive with one pull, for previews, screenshots
    /// and tests of what shows a summary. None of it was measured.
    public static var sample: DriveSummary {
        var summary = DriveSummary(name: "drive-0815", seconds: 1838, rows: 11212)
        summary.started = "2026-11-14T08:15:04.118000-07:00"
        summary.madeBy = "Pin16 1.0 (9) on iPhone, ELM327 adapter over Bluetooth"
        summary.blocks = ["2101", "2103", "2185", "2125", "2182", "06A1", "06A2", "06A3", "06A4", "06A5", "06A6", "06A7"]
        summary.paced = true
        summary.miles = 14.6
        summary.gpsMiles = 15.3
        summary.speedOverGPS = 0.95
        summary.movingSeconds = 1502
        summary.idleSeconds = 311
        summary.engineOffSeconds = 25
        summary.topMph = 68.4
        summary.movingMph = 35.0
        summary.gallons = 0.97
        summary.mpg = 15.1
        summary.extremes = [
            Extreme(field: "rpm", title: "Engine speed", unit: "rpm", lowest: 0, highest: 5180,
                    lowestAt: 1820, highestAt: 742.6, level: .caution),
            Extreme(field: "boost", title: "Boost", unit: "psi", lowest: -11.2, highest: 6.8,
                    lowestAt: 96.2, highestAt: 741.9, isEstimate: true),
            Extreme(field: "coolant", title: "Coolant", unit: "°F", lowest: 121, highest: 196,
                    lowestAt: 0, highestAt: 1310),
            Extreme(field: "iat", title: "Intake air", unit: "°F", lowest: 48, highest: 97,
                    lowestAt: 402, highestAt: 1766),
            Extreme(field: "atf_temp", title: "Transmission fluid", unit: "°F", lowest: 88, highest: 171,
                    lowestAt: 0, highestAt: 1702),
            Extreme(field: "battery", title: "Battery", unit: "V", lowest: 12.1, highest: 14.3,
                    lowestAt: 1826, highestAt: 210),
        ]
        summary.trims = [
            Trim(bank: 1, kind: .long, percent: 2.3, seconds: 1790),
            Trim(bank: 2, kind: .long, percent: 3.1, seconds: 1790),
            Trim(bank: 1, kind: .short, percent: -0.8, seconds: 1790),
            Trim(bank: 2, kind: .short, percent: -0.4, seconds: 1790),
        ]
        summary.trimsOutOfRange = [
            Trim(bank: 2, kind: .long, percent: 11.7, seconds: 42, rpm: TrimMap.rpmText(column: 3), load: TrimMap.loadText(row: 2)),
        ]
        var pull = Pull(start: 738.2, seconds: 5.9)
        pull.mphStart = 31
        pull.mphEnd = 67
        pull.rpmLowest = 3120
        pull.rpmHighest = 5180
        pull.peakBoostPsi = 6.8
        pull.peakBoostRPM = 5050
        pull.peakPowerHp = 302
        pull.peakTorqueLbFt = 331
        pull.advanceLowest = 14.5
        pull.advanceHighest = 23
        pull.intakeRiseF = 9
        pull.shifts = 1
        summary.pulls = [pull]
        summary.gears = [
            GearTime(gear: 1, seconds: 212),
            GearTime(gear: 2, seconds: 188),
            GearTime(gear: 3, seconds: 301),
            GearTime(gear: 4, seconds: 455),
            GearTime(gear: 5, seconds: 657),
        ]
        summary.lockupSeconds = 590
        summary.driveModes = [
            ModeTime(mode: .twoWheel, seconds: 1492),
            ModeTime(mode: .fourHigh, seconds: 303),
            ModeTime(mode: .fourLow, seconds: 43),
        ]
        summary.marks = [402.5, 512.0]
        summary.timing = Timing(
            readsPerSecond: 11.4,
            slowSeconds: 60,
            slowStretches: [
                SlowStretch(from: 840, seconds: 30, readsPerSecond: 3.1, adapterSeconds: 29.2, appSeconds: 0.8, pausedSeconds: 0),
                SlowStretch(from: 870, seconds: 30, readsPerSecond: 4.0, adapterSeconds: 29.0, appSeconds: 1.0, pausedSeconds: 0),
            ]
        )
        summary.switches = [
            SwitchBit(block: "2125", byte: 2, mask: 1, onAtStart: false, changes: 2,
                      firstChangeAt: 410.0, secondsOn: 95.5, reads: 214),
        ]
        let speed: [Double?] = (0..<60).map { (index: Int) -> Double? in
            let wave = sin(Double(index) / 60 * Double.pi)
            return (wave * 62 + Double(index % 7)).rounded()
        }
        summary.traces = [
            Trace(field: "speed", title: "Speed", unit: "mph", step: 1838.0 / 59, values: speed),
        ]
        // One misfire on cylinder 2 before the recording began, and two on cylinder 5
        // during the pull.
        var duringPull = Misfires.Added(cylinder: 5, count: 2, seconds: 746.1, since: 736.4)
        duringPull.mphLowest = 30.6
        duringPull.mphHighest = 66.2
        duringPull.rpmLowest = 3080
        duringPull.rpmHighest = 5180
        duringPull.loadHighest = 100
        duringPull.gears = [2, 3]
        duringPull.boostHighestPsi = 6.8
        summary.misfires = Misfires(
            atStart: 1,
            atEnd: 3,
            tenDriveAverage: 0,
            cylinders: (1...6).map { (number: Int) -> Misfires.Cylinder in
                Misfires.Cylinder(number: number, atStart: number == 2 ? 1 : 0,
                                  atEnd: number == 2 ? 1 : number == 5 ? 2 : 0, tenDriveAverage: 0)
            },
            added: [duringPull]
        )
        return summary
    }
}
