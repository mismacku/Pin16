import Foundation

/// Fuel used, worked out from the air the engine takes in.
///
/// The engine computer reports airflow and the air-fuel sensors report lambda, but not
/// the fuel itself, so it is worked out:
///
///     fuel (g/s) = airflow (g/s) / (lambda x stoichiometric ratio) x correction
///
/// It is an estimate. It rests on the airflow meter's calibration, on the air-fuel
/// sensors (which sit downstream and lag the injectors a little), and on the blend in the
/// tank matching the constants below. `correction` is the owner's factor for matching it
/// to what the pump says over a few tanks.
public enum FuelEconomy {

    // MARK: The fuel
    //
    // Pump petrol with up to 10% ethanol (E10), which is what the truck runs on.

    /// Mass of air to burn one mass of E10 exactly: 14.08 to 1. Plain petrol is 14.7;
    /// ethanol's oxygen brings the blend down.
    public static let stoichiometricRatio = 14.08
    /// Grams in one US gallon of E10 (about 0.745 kg/L).
    public static let gramsPerGallon = 2819.0
    /// Grams in a pound.
    public static let gramsPerPound = 453.59237

    // MARK: Limits

    /// Lambda at or above this is the air-fuel sensor at the lean end of its range: with
    /// the throttle closed, the engine computer has cut the fuel on the overrun.
    public static let fuelCutLambda = 1.9
    /// Absolute throttle at or under this counts as closed. The truck reads 17.6% at a
    /// warm idle, and the throttle closes at least that far on the overrun.
    public static let closedThrottle = 20.0
    /// The most instant mpg shown. Coasting uses next to no fuel, so it would run off
    /// toward infinity.
    public static let instantCap = 99.0

    static let kilometresPerMile = 1.609344

    /// The values the screens list. Each is in the unit it is shown in.
    public static let instantField = Field(
        name: "mpg",
        poll: "",
        byteOffset: 0,
        unit: "mpg",
        note: "estimated: instant fuel economy, fuel worked out from airflow and lambda; none at a standstill"
    )
    public static let rateField = Field(
        name: "fuel_rate",
        poll: "",
        byteOffset: 0,
        unit: "gal/h",
        note: "estimated: fuel flow worked out from airflow and lambda, times the fuel correction in Settings"
    )

    /// The lambda to work fuel out with: the mean of the banks that report a believable
    /// reading, or 1 (the exact mixture) when neither does. A reading outside 0.5 to 2 is
    /// a sensor that is not ready, not a mixture.
    public static func lambda(from values: [String: Double]) -> Double {
        let readings = ["lambda_b1", "lambda_b2"]
            .compactMap { values[$0] }
            .filter { $0 >= 0.5 && $0 <= 2.0 }
        guard !readings.isEmpty else { return 1.0 }
        return readings.reduce(0, +) / Double(readings.count)
    }

    /// Fuel in g/s from airflow in g/s, lambda, and absolute throttle in percent. Zero on
    /// the overrun with the fuel cut: lambda at the sensor's limit with the throttle closed.
    public static func gramsPerSecond(airflow: Double, lambda: Double, throttle: Double?,
                                      correction: Double) -> Double {
        if lambda >= fuelCutLambda, let throttle = throttle, throttle <= closedThrottle {
            return 0
        }
        guard airflow > 0, lambda > 0 else { return 0 }
        return airflow / (lambda * stoichiometricRatio) * correction
    }

    /// Engine speed below which the engine is not running, rpm.
    public static let runningRPM = 400.0

    /// Fuel in g/s from one pass's values in the rules file's units. Nil without airflow.
    /// Zero while the engine is not turning: with the key on and the engine off the
    /// airflow meter still reads a little, and none of it is fuel.
    public static func gramsPerSecond(from values: [String: Double], correction: Double) -> Double? {
        guard let airflow = values["maf"] else { return nil }
        if let rpm = values["rpm"], rpm < runningRPM {
            return 0
        }
        return gramsPerSecond(airflow: airflow, lambda: lambda(from: values),
                              throttle: values["throttle"], correction: correction)
    }

    /// US gallons an hour from grams a second.
    public static func gallonsPerHour(gramsPerSecond: Double) -> Double {
        gramsPerSecond * 3600 / gramsPerGallon
    }

    /// Pounds an hour from grams a second.
    public static func poundsPerHour(gramsPerSecond: Double) -> Double {
        gramsPerSecond * 3600 / gramsPerPound
    }

    /// Instant mpg from speed in km/h and fuel in gal/h, no more than `instantCap`. Nil
    /// at a standstill, where there is no distance to divide by: show gal/h there.
    public static func instantMPG(speedKmh: Double, gallonsPerHour: Double) -> Double? {
        guard speedKmh > 0 else { return nil }
        let mph = speedKmh / kilometresPerMile
        guard gallonsPerHour > 0 else { return instantCap }
        return min(mph / gallonsPerHour, instantCap)
    }
}
