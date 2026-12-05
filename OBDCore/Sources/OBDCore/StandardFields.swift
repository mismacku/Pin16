import Foundation

/// Fields the app reads with standard OBD-II requests (service `01`), on top of the
/// Toyota blocks in the rules file.
///
/// They are declared here, in the same `Field` form, because `rules.json` is a copy that
/// is not edited in this repository. Every request here must already be on
/// `ReadOnlyPolicy.readServices`; `StandardFieldsTests` checks that.
public enum StandardFields {

    /// Barometric pressure, request `01 33`: one byte, in kPa. The truck answers it; the
    /// value comes from the sensor inside the airflow meter.
    public static let barometer = Field(
        name: "baro",
        poll: "0133",
        byteOffset: 1,
        width: 1,
        scale: 1,
        unit: "kPa",
        note: "barometric pressure, standard request 01 33"
    )

    /// One raw count of the air-fuel sensors' lambda: the standard requests `01 34` and
    /// `01 38` give it in two bytes, 0 to just under 2.
    static let lambdaPerCount = 2.0 / 65536.0

    /// The air-fuel ratio shown for lambda 1. It is petrol's, the scale air-fuel gauges
    /// are marked in, whatever blend is in the tank.
    public static let stoichiometricRatio = 14.7

    /// Lambda and air-fuel ratio as the truck's own air-fuel sensors report them, ahead
    /// of the catalysts: bank 1 with request `01 34`, bank 2 with `01 38`. Lambda 1 is
    /// the chemically exact mixture; below 1 is rich. The ratio is the same reading
    /// times 14.7.
    public static let airFuel: [Field] = [
        airFuelField("lambda_b1", poll: "0134", scale: lambdaPerCount, unit: "\u{3BB}", what: "lambda, bank 1"),
        airFuelField("lambda_b2", poll: "0138", scale: lambdaPerCount, unit: "\u{3BB}", what: "lambda, bank 2"),
        airFuelField("afr_b1", poll: "0134", scale: lambdaPerCount * stoichiometricRatio, unit: ":1", what: "air-fuel ratio, bank 1"),
        airFuelField("afr_b2", poll: "0138", scale: lambdaPerCount * stoichiometricRatio, unit: ":1", what: "air-fuel ratio, bank 2"),
    ]

    public static let all: [Field] = [barometer] + airFuel

    private static func airFuelField(_ name: String, poll: String, scale: Double, unit: String, what: String) -> Field {
        let request = poll.prefix(2) + " " + poll.suffix(2)
        return Field(
            name: name,
            poll: poll,
            byteOffset: 1,
            width: 2,
            bigEndian: true,
            scale: scale,
            unit: unit,
            note: "\(what), from the air-fuel sensor, standard request \(request)"
        )
    }
}

extension Rules {

    /// These rules followed by the standard fields. A name the rules file already has
    /// wins, so the file can take a field over later without a change here.
    public func addingStandardFields() -> Rules {
        let taken = Set(fields.map(\.name))
        return Rules(fields: fields + StandardFields.all.filter { !taken.contains($0.name) })
    }
}
