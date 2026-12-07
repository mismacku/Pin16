import Foundation

/// How the truck is driving its wheels: the rear pair, all four, or all four through the
/// transfer case's low range.
///
/// It is read from two flags of the rules file, `four_wheel_drive` and `low_range`. Low
/// range has only ever been seen with four-wheel drive on, and on this truck cannot be
/// had without it, so low range alone is still taken as four low.
public enum DriveMode: String, CaseIterable, Codable, Sendable {
    case twoWheel = "2WD"
    case fourHigh = "4H"
    case fourLow = "4L"

    /// The fields this is read from.
    public static let fields: Set<String> = ["four_wheel_drive", "low_range"]

    /// As the Dash and the reports write it: "2WD", "4H" or "4L".
    public var label: String { rawValue }

    /// The mode in a set of decoded values, or nil where neither flag has been read.
    public init?(values: [String: Double]) {
        let fourWheel = values["four_wheel_drive"]
        let low = values["low_range"]
        guard fourWheel != nil || low != nil else { return nil }
        if (low ?? 0) >= 0.5 {
            self = .fourLow
        } else if (fourWheel ?? 0) >= 0.5 {
            self = .fourHigh
        } else {
            self = .twoWheel
        }
    }
}
