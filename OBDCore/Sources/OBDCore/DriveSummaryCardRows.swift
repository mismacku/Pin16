import Foundation

/// What the recording's page in the app shows of its summary, as text, chosen and in
/// order: a few headline figures, the peaks, and short notes only where there is
/// something to say.
///
/// A row whose value the summary does not have is left out, so a summary with nothing in
/// it gives no rows at all. Every number is worded by `DriveSummaryFormat`, so the phone
/// and the report page agree. What is already one tap away on the page (the pulls one by
/// one, the fuel trim map) and what is only for the report page (switch bits, traces) is
/// not here.
public struct DriveSummaryCardRows: Equatable, Sendable {

    /// One of the headline numbers.
    public struct Figure: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        /// A second, quieter line under the value, if there is one worth showing.
        public var detail: String?

        public init(id: String, title: String, value: String, detail: String? = nil) {
            self.id = id
            self.title = title
            self.value = value
            self.detail = detail
        }
    }

    /// The highest one value reached, and how that stands against its limits.
    public struct Peak: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var level: DriveSummary.Level

        public init(id: String, title: String, value: String, level: DriveSummary.Level) {
            self.id = id
            self.title = title
            self.value = value
            self.level = level
        }

        /// The level in a word, so it does not rest on colour alone. Nil when normal.
        public var levelWord: String? {
            switch level {
            case .normal:
                return nil
            case .caution:
                return "caution"
            case .danger:
                return "danger"
            }
        }
    }

    /// A short line about one part of the drive.
    public struct Note: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var text: String
        /// Caution when the note points at something worth a look.
        public var level: DriveSummary.Level

        public init(id: String, title: String, text: String, level: DriveSummary.Level = .normal) {
            self.id = id
            self.title = title
            self.text = text
            self.level = level
        }
    }

    public var figures: [Figure]
    public var peaks: [Peak]
    public var notes: [Note]

    /// True when the summary has nothing to show.
    public var isEmpty: Bool {
        figures.isEmpty && peaks.isEmpty && notes.isEmpty
    }

    /// Peaks the summary keeps that the card does not show (see `init(summary:)`).
    static let pageOnlyPeaks: Set<String> = ["knock_feedback"]

    public init(summary: DriveSummary) {
        figures = Self.figures(of: summary)
        // The card shows each value's highest. The knock feedback's highest is 0 (no
        // retard) and its lowest rests at -3 degrees on every cold start, so it is left to
        // the report page, which shows both with their times.
        peaks = summary.extremes.filter { (extreme: DriveSummary.Extreme) -> Bool in
            !Self.pageOnlyPeaks.contains(extreme.field)
        }.map { (extreme: DriveSummary.Extreme) -> Peak in
            Peak(
                id: extreme.field,
                title: extreme.isEstimate ? extreme.title + " (estimated)" : extreme.title,
                value: DriveSummaryFormat.value(extreme.highest, unit: extreme.unit),
                level: extreme.level
            )
        }
        notes = Self.notes(of: summary)
    }

    // MARK: Figures

    private static func figures(of summary: DriveSummary) -> [Figure] {
        var out: [Figure] = []
        if let miles = summary.miles {
            out.append(Figure(id: "distance", title: "Distance", value: DriveSummaryFormat.miles(miles)))
        }
        if let mpg = summary.mpg {
            let detail = summary.gallons.map { (gallons: Double) -> String in
                DriveSummaryFormat.gallons(gallons) + " used"
            }
            out.append(Figure(id: "mpg", title: "Estimated mpg", value: DriveSummaryFormat.mpg(mpg), detail: detail))
        }
        if let moving = summary.movingSeconds {
            let detail = summary.idleSeconds.map { (idle: Double) -> String in
                DriveSummaryFormat.duration(idle) + " idling"
            }
            out.append(Figure(id: "moving", title: "Time moving", value: DriveSummaryFormat.duration(moving), detail: detail))
        }
        if let top = summary.topMph {
            let detail = summary.movingMph.map { (average: Double) -> String in
                DriveSummaryFormat.mph(average) + " average"
            }
            out.append(Figure(id: "top", title: "Top speed", value: DriveSummaryFormat.mph(top), detail: detail))
        }
        return out
    }

    // MARK: Notes

    private static func notes(of summary: DriveSummary) -> [Note] {
        var out: [Note] = []
        if let misfires = misfireNote(summary) {
            out.append(misfires)
        }
        if let trims = trimNote(summary) {
            out.append(trims)
        }
        if let pulls = pullNote(summary) {
            out.append(pulls)
        }
        if let drive = driveNote(summary) {
            out.append(drive)
        }
        if let slow = slowNote(summary) {
            out.append(slow)
        }
        if let speed = speedNote(summary) {
            out.append(speed)
        }
        return out
    }

    /// How many misfires the engine computer counted this drive, how many of them before
    /// the recording began, and on which cylinders. The number is said, not judged, so
    /// the note has the default level. Nothing when the monitor was not read or counted
    /// none.
    private static func misfireNote(_ summary: DriveSummary) -> Note? {
        guard let misfires = summary.misfires, misfires.atEnd > 0 else { return nil }
        var text = "\(misfires.atEnd) this drive"
        if misfires.atStart >= misfires.atEnd {
            text += misfires.atEnd == 1 ? " (before recording began)" : " (all before recording began)"
        } else if misfires.atStart > 0 {
            text += " (\(misfires.atStart) before recording began)"
        }
        let numbers = misfires.cylinders.filter { (cylinder: DriveSummary.Misfires.Cylinder) -> Bool in
            cylinder.atEnd > 0
        }.map { (cylinder: DriveSummary.Misfires.Cylinder) -> String in
            "\(cylinder.number)"
        }
        if !numbers.isEmpty {
            text += ", on " + (numbers.count == 1 ? "cylinder " : "cylinders ") + DriveSummaryFormat.list(numbers)
        }
        return Note(id: "misfires", title: "Misfires", text: text)
    }

    /// The worst place on the fuel trim map, and how many more there are.
    private static func trimNote(_ summary: DriveSummary) -> Note? {
        guard let worst = summary.trimsOutOfRange.first else { return nil }
        let kind = worst.kind == .long ? "long" : "short"
        var text = "Bank \(worst.bank) \(kind) " + DriveSummaryFormat.percent(worst.percent)
            + " at " + DriveSummaryFormat.place(of: worst)
        let more = summary.trimsOutOfRange.count - 1
        if more == 1 {
            text += ", and 1 more place"
        } else if more > 1 {
            text += ", and \(more) more places"
        }
        return Note(id: "trims", title: "Fuel trims out of range", text: text, level: .caution)
    }

    /// How many pulls, and the best estimated boost among them.
    private static func pullNote(_ summary: DriveSummary) -> Note? {
        let count = summary.pulls.count
        guard count > 0 else { return nil }
        var text = count == 1 ? "1 at full throttle" : "\(count) at full throttle"
        let boosts = summary.pulls.compactMap { (pull: DriveSummary.Pull) -> Double? in pull.peakBoostPsi }
        if let best = boosts.max() {
            text += ", best estimated boost " + DriveSummaryFormat.value(best, unit: "psi")
        }
        return Note(id: "pulls", title: count == 1 ? "Pull" : "Pulls", text: text)
    }

    /// How long the truck was in four-wheel drive, high and low. Nothing for a drive
    /// that stayed in two-wheel drive.
    private static func driveNote(_ summary: DriveSummary) -> Note? {
        let used = (summary.driveModes ?? []).filter { (time: DriveSummary.ModeTime) -> Bool in
            time.mode != .twoWheel && time.seconds > 0
        }
        guard !used.isEmpty else { return nil }
        let text = used.map { (time: DriveSummary.ModeTime) -> String in
            DriveSummaryFormat.duration(time.seconds) + " in " + time.mode.label
        }.joined(separator: ", ")
        return Note(id: "drive", title: "Four-wheel drive", text: text)
    }

    /// How much of the recording read slowly, and whether the adapter was why.
    private static func slowNote(_ summary: DriveSummary) -> Note? {
        guard let timing = summary.timing, timing.slowSeconds > 0, !timing.slowStretches.isEmpty else { return nil }
        var text = DriveSummaryFormat.duration(timing.slowSeconds)
        let share = DriveSummaryFormat.share(timing.slowSeconds, of: summary.seconds)
        if share != DriveSummaryFormat.none {
            text += ", " + share + " of the recording"
        }
        var stretchSeconds = 0.0
        var adapterSeconds = 0.0
        for stretch in timing.slowStretches {
            stretchSeconds += stretch.seconds
            adapterSeconds += stretch.adapterSeconds
        }
        if stretchSeconds > 0 && adapterSeconds > stretchSeconds / 2 {
            text += "; mostly waiting on the adapter"
        }
        return Note(id: "slow", title: "Slow reading", text: text)
    }

    /// The truck's speed against GPS, and the distance by GPS.
    private static func speedNote(_ summary: DriveSummary) -> Note? {
        let check = DriveSummaryFormat.speedCheck(summary.speedOverGPS)
        guard check != DriveSummaryFormat.none else { return nil }
        var text = check.prefix(1).uppercased() + String(check.dropFirst())
        if !check.hasSuffix("GPS") {
            text += " against GPS"
        }
        if let gpsMiles = summary.gpsMiles {
            text += "; " + DriveSummaryFormat.miles(gpsMiles) + " by GPS"
        }
        return Note(id: "speed", title: "Speedometer", text: text)
    }
}
