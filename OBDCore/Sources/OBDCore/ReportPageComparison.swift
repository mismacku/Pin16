import Foundation

/// This drive against earlier ones, for the few numbers where that says something: a
/// figure that drifts from what is usual for the truck is worth a look.
enum ReportPageComparison {

    /// Fewer earlier drives than this and the usual figure is said to rest on too few.
    static let enoughDrives = 3

    /// A number that is compared across drives.
    enum Metric: CaseIterable {
        case mpg
        case coolant
        case intake
        case transmission
        case longTrimBank1
        case longTrimBank2
        case boost
        /// The misfires the engine computer counted this drive, before the recording
        /// began included. Only drives whose recording read the misfire monitor have it.
        case misfires

        var title: String {
            switch self {
            case .mpg: return "Fuel economy, estimated"
            case .coolant: return "Highest coolant"
            case .intake: return "Highest intake air"
            case .transmission: return "Highest transmission fluid"
            case .longTrimBank1: return "Average long fuel trim, bank 1"
            case .longTrimBank2: return "Average long fuel trim, bank 2"
            case .boost: return "Peak boost, estimated"
            case .misfires: return "Misfires counted"
            }
        }

        /// The number in a summary, or nil when that drive does not have it.
        func value(in summary: DriveSummary) -> Double? {
            let value: Double?
            switch self {
            case .mpg:
                value = summary.mpg
            case .coolant:
                value = Self.highest("coolant", in: summary)
            case .intake:
                value = Self.highest("iat", in: summary)
            case .transmission:
                value = Self.highest("atf_temp", in: summary)
            case .longTrimBank1:
                value = Self.longTrim(bank: 1, in: summary)
            case .longTrimBank2:
                value = Self.longTrim(bank: 2, in: summary)
            case .boost:
                value = Self.highest("boost", in: summary)
                    ?? summary.pulls.compactMap { (pull: DriveSummary.Pull) -> Double? in pull.peakBoostPsi }.max()
            case .misfires:
                value = summary.misfires.map { (misfires: DriveSummary.Misfires) -> Double in Double(misfires.atEnd) }
            }
            guard let found = value, found.isFinite else { return nil }
            return found
        }

        /// The number in words, as everywhere else on the page.
        func text(_ value: Double) -> String {
            switch self {
            case .mpg:
                return DriveSummaryFormat.mpg(value)
            case .coolant, .intake, .transmission:
                return DriveSummaryFormat.value(value, unit: "°F")
            case .longTrimBank1, .longTrimBank2:
                return DriveSummaryFormat.percent(value)
            case .boost:
                return DriveSummaryFormat.value(value, unit: "psi")
            case .misfires:
                return DriveSummaryFormat.count(value)
            }
        }

        private static func highest(_ field: String, in summary: DriveSummary) -> Double? {
            summary.extremes.first { (extreme: DriveSummary.Extreme) -> Bool in extreme.field == field }?.highest
        }

        private static func longTrim(bank: Int, in summary: DriveSummary) -> Double? {
            summary.trims.first { (trim: DriveSummary.Trim) -> Bool in
                trim.bank == bank && trim.kind == .long && trim.rpm == nil && trim.load == nil
            }?.percent
        }
    }

    /// One compared number: this drive's, the earlier drives' that have it, and the usual.
    struct Row: Equatable {
        var metric: Metric
        var this: Double
        var earlier: [Double]
        var usual: Double
    }

    /// The rows worth showing: each number this drive has and at least one earlier
    /// drive has too.
    static func rows(summary: DriveSummary, earlier: [DriveSummary]) -> [Row] {
        var rows: [Row] = []
        for metric in Metric.allCases {
            guard let this = metric.value(in: summary) else { continue }
            let others = earlier.compactMap { (drive: DriveSummary) -> Double? in metric.value(in: drive) }
            guard let usual = median(others) else { continue }
            rows.append(Row(metric: metric, this: this, earlier: others, usual: usual))
        }
        return rows
    }

    /// The middle value, or the mean of the middle two; nil for none.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[middle]
        }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }
}
