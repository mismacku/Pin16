import Foundation
import OBDCore

/// `summary`: makes a recording's drive summary and prints it as JSON, the same bytes
/// `--save` writes beside the recording.
enum SummaryCommand {

    static func run(_ arguments: [String]) throws {
        let options = try Arguments(
            arguments,
            flags: ["--save"],
            single: ["--pedal-released", "--pedal-floored", "--fuel-correction"]
        )
        let csv = try ToolFiles.recording(try options.single("recording"))

        // The pedal's two readings only mean something together.
        let released = try options.number("--pedal-released")
        let floored = try options.number("--pedal-floored")
        var pedal: PedalRange?
        switch (released, floored) {
        case let (released?, floored?):
            let range = PedalRange(released: released, floored: floored)
            guard range.isUsable else {
                throw ToolError.usage("--pedal-released and --pedal-floored are too close together to measure travel between")
            }
            pedal = range
        case (nil, nil):
            pedal = nil
        default:
            throw ToolError.usage("give --pedal-released and --pedal-floored together")
        }
        let correction = try options.number("--fuel-correction")
        if let correction = correction, correction <= 0 {
            throw ToolError.usage("--fuel-correction must be above zero")
        }

        let summary = try SummaryFiles.make(csv: csv, pedal: pedal, fuelCorrection: correction)
        let data = try summary.encoded()
        if options.has("--save") {
            try ToolFiles.write(data, to: DriveSummary.url(beside: csv))
        }
        emit(data)
    }
}
