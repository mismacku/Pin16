import Foundation
import OBDCore

/// The line under a recording's name in the Recordings list, from the summary saved
/// beside it: "6.1 mi, 14.2 mpg estimated, 4 misfires".
///
/// It says only what the summary has, in this order: the distance, the estimated mpg,
/// the misfires the engine computer counted, the pulls, and the time in four-wheel drive.
/// Every number is worded by `DriveSummaryFormat`, and the misfires as the recording's
/// page words them, so the list and the page agree. The list reads a summary already
/// saved and never makes one: that is the recording's page's work.
enum RecordingSummaryLine {

    /// The line, or nil when the summary has none of these, so the list can fall back to
    /// what the recording's sidecar says.
    static func text(for summary: DriveSummary) -> String? {
        var parts: [String] = []
        if let miles = summary.miles {
            parts.append(DriveSummaryFormat.miles(miles))
        }
        if let mpg = summary.mpg {
            parts.append(DriveSummaryFormat.mpg(mpg) + " estimated")
        }
        if let misfires = misfires(summary.misfires) {
            parts.append(misfires)
        }
        let pulls = summary.pulls.count
        if pulls > 0 {
            parts.append(pulls == 1 ? "1 pull" : "\(pulls) pulls")
        }
        parts.append(contentsOf: fourWheelDrive(summary.driveModes))
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "4 misfires", with the page's words for any counted before the recording began:
    /// "1 misfire (before recording began)", "3 misfires (all before recording began)",
    /// "4 misfires (1 before recording began)". Nil when the monitor was not read or
    /// counted none.
    static func misfires(_ misfires: DriveSummary.Misfires?) -> String? {
        guard let misfires = misfires, misfires.atEnd > 0 else { return nil }
        var text = misfires.atEnd == 1 ? "1 misfire" : "\(misfires.atEnd) misfires"
        if misfires.atStart >= misfires.atEnd {
            text += misfires.atEnd == 1 ? " (before recording began)" : " (all before recording began)"
        } else if misfires.atStart > 0 {
            text += " (\(misfires.atStart) before recording began)"
        }
        return text
    }

    /// "1:12 in 4L" for each four-wheel drive mode the truck spent time in. Nothing for a
    /// drive that stayed in two-wheel drive, or a summary that does not know.
    static func fourWheelDrive(_ modes: [DriveSummary.ModeTime]?) -> [String] {
        let used = (modes ?? []).filter { (time: DriveSummary.ModeTime) -> Bool in
            time.mode != .twoWheel && time.seconds > 0
        }
        return used.map { (time: DriveSummary.ModeTime) -> String in
            DriveSummaryFormat.duration(time.seconds) + " in " + time.mode.label
        }
    }
}
