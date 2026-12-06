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

    /// Summarises a recording already read.
    public static func make(reading: CaptureReading, rules: Rules, inputs: Inputs) -> DriveSummary {
        var summary = DriveSummary(name: inputs.name, seconds: reading.duration, rows: reading.rows.count)
        summary.pedalReleased = inputs.pedal.released
        summary.pedalFloored = inputs.pedal.floored
        summary.fuelCorrection = inputs.fuelCorrection
        summary.marks = inputs.marks.map(\.elapsed)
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
}
