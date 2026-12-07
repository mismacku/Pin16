import Foundation

/// Fields the app reads with standard OBD-II requests (services `01` and `06`), on top
/// of the Toyota blocks in the rules file.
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

    // MARK: Read only when a recording asks for them

    /// The misfire monitor's counts, standard requests `06 A1` (all cylinders) to `06 A7`
    /// (cylinders 1 to 6): the emissions monitor's own totals, as Codes, Monitors shows
    /// them. Each reply is two Mode 06 records of 9 bytes, test `0B` then test `0C`, each
    /// with unit-and-scaling id `24` (a plain count). Test `0C` (bytes 12 and 13) is this
    /// driving cycle's count, which starts again at 0 at each key-on; test `0B` (bytes 3
    /// and 4) is the average over the last ten driving cycles. Every reply in the two
    /// recordings that read these blocks on 2026-12-06 had that layout, 18 bytes long.
    public static let misfires: [Field] = misfireFields(test: 0x0C, name: "misfires", what: "misfires counted this driving cycle")
        + misfireFields(test: 0x0B, name: "misfires_avg", what: "the average misfire count over the last ten driving cycles")

    /// The fuel trims as a generic scan tool reads them, requests `01 06` to `01 09`: one
    /// byte each, 128 is 0%. The same trims the Toyota blocks carry, by the standard road.
    public static let standardTrims: [Field] = [
        trimField("std_short_trim_b1", poll: "0106", what: "short-term fuel trim, bank 1"),
        trimField("std_long_trim_b1", poll: "0107", what: "long-term fuel trim, bank 1"),
        trimField("std_short_trim_b2", poll: "0108", what: "short-term fuel trim, bank 2"),
        trimField("std_long_trim_b2", poll: "0109", what: "long-term fuel trim, bank 2"),
    ]

    /// The evaporative system: commanded purge, request `01 2E` (one byte, 255 is 100%),
    /// and the system's absolute vapor pressure, request `01 53` (two bytes, in 1/200 kPa).
    public static let evap: [Field] = [
        Field(name: "evap_purge", poll: "012E", byteOffset: 1, width: 1, scale: 100.0 / 255.0, unit: "%",
              note: "commanded evaporative purge, standard request 01 2E"),
        Field(name: "evap_pressure", poll: "0153", byteOffset: 1, width: 2, bigEndian: true, scale: 1.0 / 200.0,
              unit: "kPa", note: "evaporative system vapor pressure, absolute, standard request 01 53"),
    ]

    /// Accelerator pedal position D, request `01 49` (one byte, 255 is 100%), and absolute
    /// load, request `01 43` (two bytes, 255 is 100%; it runs past 100 under boost).
    public static let pedalAndLoad: [Field] = [
        Field(name: "pedal_d", poll: "0149", byteOffset: 1, width: 1, scale: 100.0 / 255.0, unit: "%",
              note: "accelerator pedal position D, standard request 01 49"),
        Field(name: "load_abs", poll: "0143", byteOffset: 1, width: 2, bigEndian: true, scale: 100.0 / 255.0,
              unit: "%", note: "absolute load, standard request 01 43"),
    ]

    /// Fields whose blocks the app reads only when a recording asks for them (their
    /// groups are not ticked unless the owner chooses them). They decode wherever their
    /// blocks are: in a recording, in its summary and report page, while it plays back,
    /// and on screen while it is being made. The link does not read them otherwise, so
    /// the blocks read with no recording running stay as they were.
    public static let recordingOnly: [Field] = misfires + standardTrims + evap + pedalAndLoad

    /// The blocks of `recordingOnly`.
    public static let recordingOnlyPolls: Set<Poll> = Set(recordingOnly.compactMap { Poll(key: $0.poll) })

    /// Whether the field is one of `recordingOnly`.
    public static func isRecordingOnly(_ name: String) -> Bool {
        recordingOnlyNames.contains(name)
    }

    private static let recordingOnlyNames: Set<String> = Set(recordingOnly.map(\.name))

    public static let all: [Field] = [barometer] + airFuel + recordingOnly

    /// Seven fields for one misfire test: `<name>` from `06 A1` (all cylinders) and
    /// `<name>_cyl1` to `<name>_cyl6` from `06 A2` to `06 A7`.
    private static func misfireFields(test: UInt8, name: String, what: String) -> [Field] {
        // The record with test 0B comes first in the reply, test 0C second: its value is
        // at byte 3 or 12 of the reply data, after the monitor, test and scaling ids.
        let offset = test == 0x0B ? 3 : 12
        let testID = String(format: "%02X", test)
        return (0...6).map { index in
            let monitor = String(format: "%02X", 0xA1 + index)
            let cylinder = index == 0 ? "all cylinders" : "cylinder \(index)"
            return Field(
                name: index == 0 ? name : "\(name)_cyl\(index)",
                poll: "06" + monitor,
                byteOffset: offset,
                width: 2,
                bigEndian: true,
                note: "\(what), \(cylinder), standard request 06 \(monitor), test \(testID)"
            )
        }
    }

    private static func trimField(_ name: String, poll: String, what: String) -> Field {
        let request = poll.prefix(2) + " " + poll.suffix(2)
        return Field(
            name: name,
            poll: poll,
            byteOffset: 1,
            width: 1,
            scale: 100.0 / 128.0,
            add: -100,
            unit: "%",
            note: "\(what), standard request \(request)"
        )
    }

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

    /// The blocks to read with no recording running: every block of the fields but the
    /// ones only a recording asks for (`StandardFields.recordingOnlyPolls`).
    public var livePolls: [Poll] {
        polls.filter { !StandardFields.recordingOnlyPolls.contains($0) }
    }
}
