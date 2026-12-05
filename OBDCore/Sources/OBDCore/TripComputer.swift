import Foundation

/// A trip's totals: distance, fuel, and time spent moving and idling.
///
/// It adds up the readings between one reply from the truck and the next, taking the mean
/// of the two ends of each interval (the trapezoid rule). A gap of more than
/// `longestGap` is the link dropping out, and is left out rather than guessed at.
///
/// Distance rests on the truck's own speed reading, which is in whole km/h and reads as
/// the speedometer does; fuel rests on `FuelEconomy`, so the averages are estimates.
public struct TripComputer: Codable, Equatable, Sendable {

    /// One reading to add.
    public struct Sample: Codable, Equatable, Sendable {
        public var time: Date
        public var speedKmh: Double
        /// Nil when there is no airflow reading to work it from.
        public var gallonsPerHour: Double?
        public var engineRunning: Bool

        public init(time: Date, speedKmh: Double, gallonsPerHour: Double?, engineRunning: Bool) {
            self.time = time
            self.speedKmh = speedKmh
            self.gallonsPerHour = gallonsPerHour
            self.engineRunning = engineRunning
        }
    }

    /// The longest time between two readings that is still added up, in seconds.
    public static let longestGap: TimeInterval = 2

    /// The average shown for the owner's trip.
    public static let averageField = Field(
        name: "mpg_trip",
        poll: "",
        byteOffset: 0,
        unit: "mpg",
        note: "estimated: average fuel economy since the Trip was last reset, fuel worked out from airflow and lambda"
    )

    public private(set) var started: Date
    public private(set) var miles: Double = 0
    public private(set) var gallons: Double = 0
    /// Seconds with the truck moving.
    public private(set) var movingSeconds: Double = 0
    /// Seconds with the engine running and the truck standing still.
    public private(set) var idleSeconds: Double = 0

    /// The reading before, which the next one is measured from. Not kept between launches.
    private var last: Sample?

    enum CodingKeys: String, CodingKey {
        case started, miles, gallons, movingSeconds, idleSeconds
    }

    public init(started: Date) {
        self.started = started
    }

    /// Adds the interval from the reading before to this one.
    public mutating func add(_ sample: Sample) {
        guard let before = last else {
            last = sample
            return
        }
        let seconds = sample.time.timeIntervalSince(before.time)
        // A reading older than the one before is out of order, and is dropped.
        guard seconds > 0 else { return }
        last = sample
        guard seconds <= Self.longestGap else { return }

        let meanKmh = (before.speedKmh + sample.speedKmh) / 2
        miles += meanKmh / FuelEconomy.kilometresPerMile * seconds / 3600
        if let rate = sample.gallonsPerHour, let rateBefore = before.gallonsPerHour {
            gallons += (rate + rateBefore) / 2 * seconds / 3600
        }
        if meanKmh > 0 {
            movingSeconds += seconds
        } else if sample.engineRunning {
            idleSeconds += seconds
        }
    }

    /// Miles per gallon over the trip. Nil until there is a tenth of a mile and some fuel
    /// to divide, as the first few yards say little.
    public var averageMPG: Double? {
        guard miles >= 0.1, gallons > 0 else { return nil }
        return miles / gallons
    }

    /// Mean speed while moving, in mph. Nil before the truck has moved.
    public var averageMPH: Double? {
        guard movingSeconds > 0 else { return nil }
        return miles / (movingSeconds / 3600)
    }
}

/// Text for the trip computer's and timers' screens.
public enum DriveFormat {

    /// What is shown for a value there is none of yet.
    public static let none = "—"

    /// A value with its unit to a number of decimal places, "12.3 mpg", or `none`.
    public static func value(_ value: Double?, decimals: Int, unit: String) -> String {
        guard let value = value, value.isFinite else { return none }
        return String(format: "%.\(max(decimals, 0))f", value) + " " + unit
    }

    /// A length of time as "0:42", "12:05" or "1:02:03".
    public static func clock(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0).rounded(.down))
        let hours = whole / 3600
        let minutes = whole / 60 % 60
        let rest = whole % 60
        let paddedSeconds = rest < 10 ? "0\(rest)" : "\(rest)"
        if hours > 0 {
            let paddedMinutes = minutes < 10 ? "0\(minutes)" : "\(minutes)"
            return "\(hours):\(paddedMinutes):\(paddedSeconds)"
        }
        return "\(minutes):\(paddedSeconds)"
    }

    /// A timed pass as "14.18 s at 126.9 mph", or `none`.
    public static func pass(_ pass: SprintResult.Pass?) -> String {
        guard let pass = pass else { return none }
        return value(pass.seconds, decimals: 2, unit: "s") + " at " + value(pass.trapMPH, decimals: 1, unit: "mph")
    }
}
