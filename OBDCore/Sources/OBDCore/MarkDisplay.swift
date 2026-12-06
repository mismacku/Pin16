import Foundation

/// How the screens speak of marks and where a tap on one takes playback. Kept here, away
/// from the views, so it can be tested.
public enum MarkDisplay {

    /// Seconds before a mark that playback jumps to, so what led up to it is seen too.
    public static let lead: TimeInterval = 2

    /// Where playback goes for `mark`: `lead` seconds before it, kept within the
    /// recording's `duration`.
    public static func jumpTarget(for mark: DriveMark, duration: TimeInterval, lead: TimeInterval = MarkDisplay.lead) -> TimeInterval {
        let target = mark.elapsed - max(lead, 0)
        return min(max(target, 0), max(duration, 0))
    }

    /// "1 mark", "3 marks".
    public static func count(_ marks: Int) -> String {
        marks == 1 ? "1 mark" : "\(marks) marks"
    }

    /// Where the tap was made, as a list shows it: "Phone" or "Watch".
    public static func source(_ source: DriveMark.Source) -> String {
        switch source {
        case .phone:
            return "Phone"
        case .watch:
            return "Watch"
        }
    }

    /// How many marks the file beside `csv` holds: 0 when there is none or it cannot be
    /// read. Read once when the list of recordings is refreshed, not on every redraw.
    public static func count(beside csv: URL) -> Int {
        let url = MarkLogFormat.url(beside: csv)
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        return (try? MarkReader.load(url).count) ?? 0
    }
}
