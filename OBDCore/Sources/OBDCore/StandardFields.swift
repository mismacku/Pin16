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

    public static let all: [Field] = [barometer]
}

extension Rules {

    /// These rules followed by the standard fields. A name the rules file already has
    /// wins, so the file can take a field over later without a change here.
    public func addingStandardFields() -> Rules {
        let taken = Set(fields.map(\.name))
        return Rules(fields: fields + StandardFields.all.filter { !taken.contains($0.name) })
    }
}
