import Foundation

/// An estimate of boost.
///
/// The engine computer measures the air going in, not the pressure in the manifold, so
/// there is no boost reading to ask it for. This works manifold pressure out from the air
/// the engine is moving, the way scan-tool apps do, and takes barometric pressure off:
///
///     manifold pressure = airflow x R x intake temperature
///                         / (M x revolutions per second x displacement / 2 x efficiency)
///
/// It is rough, and it reads low under boost: `volumetricEfficiency` is one fixed number,
/// and intake temperature is measured ahead of the supercharger, so the air in the
/// manifold is hotter than the formula assumes. Treat it as a trend, not a measurement.
public enum BoostEstimate {

    /// The 1GR-FE's swept volume, in litres.
    public static let displacement = 3.956

    /// The share of its swept volume the engine fills at manifold density. 0.75 is the
    /// value scan-tool apps fall back on when none is set; raise it and the estimate drops.
    public static let volumetricEfficiency = 0.75

    /// J/(mol K).
    static let gasConstant = 8.314462618
    /// g/mol.
    static let molarMassOfAir = 28.9647

    /// The value's entry for the screens. It is worked out, not read from a block, so it
    /// has no request and never reaches `Rules.polls`.
    public static let field = Field(
        name: "boost",
        poll: "",
        byteOffset: 0,
        unit: "kPa gauge",
        note: "estimated: manifold pressure worked out from airflow, less barometric pressure"
    )

    /// Manifold absolute pressure in kPa, from airflow in g/s, intake temperature in °C
    /// and engine speed in rpm. Nil while the engine is not turning.
    public static func manifoldPressure(airflow: Double, intakeTemperature: Double, rpm: Double) -> Double? {
        guard rpm >= 100, airflow >= 0 else { return nil }
        let kelvin = intakeTemperature + 273.15
        let litresPerSecond = rpm / 60 * displacement / 2 * volumetricEfficiency
        return airflow * gasConstant * kelvin / (molarMassOfAir * litresPerSecond)
    }

    /// Boost in kPa above barometric pressure, negative for vacuum, from one pass's decoded
    /// values in the rules file's own units. Nil when an input is missing.
    public static func boost(from values: [String: Double]) -> Double? {
        guard let airflow = values["maf"],
              let intake = values["iat"],
              let rpm = values["rpm"],
              let barometer = values[StandardFields.barometer.name],
              let manifold = manifoldPressure(airflow: airflow, intakeTemperature: intake, rpm: rpm) else {
            return nil
        }
        return manifold - barometer
    }
}
