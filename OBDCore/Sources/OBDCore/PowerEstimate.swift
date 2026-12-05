import Foundation

/// Estimates of power and torque, two ways.
///
/// **At the engine, from fuel.** An engine turns a fairly steady share of its fuel into
/// work, measured as brake-specific fuel consumption (BSFC): pounds of fuel an hour for
/// each horsepower. So
///
///     hp = fuel (lb/h) / BSFC          torque (lb-ft) = hp x 5252 / rpm
///
/// BSFC is taken as 0.50 at lambda 0.95 and leaner, rising in a straight line to 0.60 at
/// lambda 0.80 and richer, because fuel added to run rich under boost cools the charge
/// rather than making power. Both numbers are typical of a petrol engine, not measured on
/// this one, and a supercharger's drive takes some of the power; read it as a trend.
///
/// **At the wheels, from acceleration.** The force that speeds the truck up, plus what
/// the air and the tyres take, times speed:
///
///     P = (m a + 1/2 rho CdA v^2 + Crr m g) v
///
/// The mass is the owner's weight in Settings; the rotating parts' inertia, wind and
/// slope are left out, so it reads low uphill and high downhill.
public enum PowerEstimate {

    /// Frontal area times drag coefficient, m², for a double-cab pickup.
    public static let dragArea = 1.10
    /// Rolling resistance coefficient for light-truck tyres on pavement.
    public static let rollingResistance = 0.012
    /// m/s².
    public static let gravity = 9.80665
    /// Air density in kg/m³ when barometer or intake temperature is missing: about right
    /// at a mile up.
    public static let fallbackAirDensity = 1.0
    /// Watts in one horsepower.
    public static let wattsPerHorsepower = 745.699872
    /// Kilograms in a pound.
    public static let kilogramsPerPound = 0.45359237
    /// Torque is only worked out above this engine speed, where it is not dividing by
    /// next to nothing.
    public static let torqueMinimumRPM = 500.0

    /// J/(kg K), dry air.
    static let airGasConstant = 287.05

    public static let engineField = Field(
        name: "power",
        poll: "",
        byteOffset: 0,
        unit: "hp",
        note: "estimated: engine power from fuel flow and a typical fuel use per horsepower (BSFC)"
    )
    public static let torqueField = Field(
        name: "torque",
        poll: "",
        byteOffset: 0,
        unit: "lb-ft",
        note: "estimated: engine torque, the fuel-based power at the engine speed"
    )
    public static let wheelField = Field(
        name: "power_wheel",
        poll: "",
        byteOffset: 0,
        unit: "hp",
        note: "estimated: power at the wheels from acceleration, weight, drag and rolling; only while speeding up"
    )

    /// BSFC in lb/(hp h) at a lambda.
    public static func bsfc(lambda: Double) -> Double {
        if lambda >= 0.95 { return 0.50 }
        if lambda <= 0.80 { return 0.60 }
        return 0.50 + (0.95 - lambda) / (0.95 - 0.80) * 0.10
    }

    /// Engine horsepower from fuel in g/s at a lambda.
    public static func engineHorsepower(fuelGramsPerSecond: Double, lambda: Double) -> Double {
        FuelEconomy.poundsPerHour(gramsPerSecond: max(fuelGramsPerSecond, 0)) / bsfc(lambda: lambda)
    }

    /// Torque in lb-ft from horsepower and rpm. Nil at `torqueMinimumRPM` and below.
    public static func torque(horsepower: Double, rpm: Double) -> Double? {
        guard rpm > torqueMinimumRPM else { return nil }
        return horsepower * 5252 / rpm
    }

    /// Air density in kg/m³ from barometric pressure in kPa and intake temperature in °C,
    /// or `fallbackAirDensity` when either is missing. Intake air is measured ahead of the
    /// supercharger, so it is close to the air outside.
    public static func airDensity(barometer: Double?, intakeTemperature: Double?) -> Double {
        guard let barometer = barometer, let intake = intakeTemperature, barometer > 0 else {
            return fallbackAirDensity
        }
        return barometer * 1000 / (airGasConstant * (intake + 273.15))
    }

    /// Horsepower at the wheels for a mass in kg, speed in m/s, acceleration in m/s² and
    /// air density in kg/m³.
    public static func wheelHorsepower(mass: Double, speed: Double, acceleration: Double,
                                       airDensity: Double) -> Double {
        let force = mass * acceleration
            + 0.5 * airDensity * dragArea * speed * speed
            + rollingResistance * mass * gravity
        return force * speed / wattsPerHorsepower
    }
}

/// Speed and acceleration from the truck's speed readings, for the wheel power.
///
/// Speed comes in whole km/h about seven times a second, so the difference between two
/// readings is mostly the rounding. This fits a straight line to the last `window` of
/// readings by least squares and takes its slope as the acceleration and its end as the
/// speed; over a second the 1 km/h steps average out to within about 0.1 m/s².
public struct AccelerationFit: Sendable {

    /// The span of readings fitted, in seconds.
    public static let window: TimeInterval = 1.0
    /// Fewest readings, and shortest span, that give a slope worth showing.
    public static let minimumSamples = 5
    public static let minimumSpan: TimeInterval = 0.5
    /// Acceleration in m/s² below which the truck is not counted as speeding up: about
    /// three times what the rounding leaves in the slope.
    public static let minimumAcceleration = 0.3

    private var samples: [(time: Date, speed: Double)] = []

    public init() {}

    /// Adds a speed reading in km/h. A gap of more than two seconds starts afresh.
    public mutating func add(speedKmh: Double, at time: Date) {
        if let last = samples.last {
            let gap = time.timeIntervalSince(last.time)
            if gap <= 0 { return }
            if gap > TripComputer.longestGap { samples.removeAll() }
        }
        samples.append((time, speedKmh / 3.6))
        let oldest = time.addingTimeInterval(-Self.window)
        samples.removeAll { $0.time < oldest }
    }

    public mutating func reset() {
        samples.removeAll()
    }

    /// The fitted speed now in m/s and acceleration in m/s², or nil with too few readings.
    public var current: (speed: Double, acceleration: Double)? {
        guard samples.count >= Self.minimumSamples, let first = samples.first, let last = samples.last,
              last.time.timeIntervalSince(first.time) >= Self.minimumSpan else { return nil }
        let times = samples.map { $0.time.timeIntervalSince(first.time) }
        let speeds = samples.map(\.speed)
        let n = Double(samples.count)
        let meanTime = times.reduce(0, +) / n
        let meanSpeed = speeds.reduce(0, +) / n
        var covariance = 0.0
        var variance = 0.0
        for (t, v) in zip(times, speeds) {
            covariance += (t - meanTime) * (v - meanSpeed)
            variance += (t - meanTime) * (t - meanTime)
        }
        guard variance > 0 else { return nil }
        let slope = covariance / variance
        let speedNow = meanSpeed + slope * (times[times.count - 1] - meanTime)
        return (max(speedNow, 0), slope)
    }

    /// Wheel horsepower now, for a mass in kg and air density in kg/m³. Nil unless the
    /// truck is moving and speeding up by at least `minimumAcceleration`.
    public func wheelHorsepower(mass: Double, airDensity: Double) -> Double? {
        guard let now = current, now.speed > 1, now.acceleration >= Self.minimumAcceleration else {
            return nil
        }
        return PowerEstimate.wheelHorsepower(mass: mass, speed: now.speed,
                                             acceleration: now.acceleration, airDensity: airDensity)
    }
}

/// The highest of each power estimate since the last reset.
public struct PowerPeaks: Codable, Equatable, Sendable {
    public private(set) var engineHorsepower: Double?
    public private(set) var torque: Double?
    public private(set) var wheelHorsepower: Double?

    public init() {}

    /// Keeps any value higher than the peak so far; nil leaves a peak as it is.
    public mutating func note(engineHorsepower engine: Double?, torque newTorque: Double?, wheelHorsepower wheel: Double?) {
        engineHorsepower = Self.higher(engineHorsepower, engine)
        torque = Self.higher(torque, newTorque)
        wheelHorsepower = Self.higher(wheelHorsepower, wheel)
    }

    private static func higher(_ peak: Double?, _ value: Double?) -> Double? {
        guard let value = value else { return peak }
        guard let peak = peak else { return value }
        return max(peak, value)
    }
}
