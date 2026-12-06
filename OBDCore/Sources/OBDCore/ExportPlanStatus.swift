import Foundation

/// Where copying to the chosen folder stands, in the one line Settings shows.
public struct ExportPlanStatus: Equatable, Sendable {
    public let text: String
    /// The line is a problem, shown in red.
    public let isProblem: Bool

    public init(text: String, isProblem: Bool) {
        self.text = text
        self.isProblem = isProblem
    }

    /// What is said when the chosen folder cannot be opened.
    public static let unreachable = "The folder can't be reached. Choose it again."

    /// The line. `recordings` is how many finished recordings there are, nil until the
    /// folder has been looked at; `recordingsLeft` how many of them still lack a file in
    /// the folder; `copying` whether a pass is under way; and `problem` the last pass's
    /// problem in words, if it had one.
    public static func line(
        folderChosen: Bool,
        recordings: Int?,
        recordingsLeft: Int,
        copying: Bool,
        problem: String?
    ) -> ExportPlanStatus {
        guard folderChosen else {
            return ExportPlanStatus(text: "No folder chosen", isProblem: false)
        }
        if copying && recordingsLeft > 0 {
            return ExportPlanStatus(text: "Copying, \(recordingsLeft) left", isProblem: false)
        }
        if let problem = problem, !problem.isEmpty {
            return ExportPlanStatus(text: problem, isProblem: true)
        }
        guard let recordings = recordings else {
            return ExportPlanStatus(text: "Looking at the folder", isProblem: false)
        }
        if recordingsLeft > 0 {
            let noun = recordingsLeft == 1 ? "recording" : "recordings"
            return ExportPlanStatus(text: "\(recordingsLeft) \(noun) still to copy", isProblem: false)
        }
        switch recordings {
        case 0:
            return ExportPlanStatus(text: "No recordings to copy yet", isProblem: false)
        case 1:
            return ExportPlanStatus(text: "The one recording is copied", isProblem: false)
        default:
            return ExportPlanStatus(text: "All \(recordings) recordings copied", isProblem: false)
        }
    }

    /// The problem with one file, in words: "drive-0815.gps.csv could not be copied: …".
    public static func fileProblem(fileName: String, reason: String) -> String {
        "\(fileName) could not be copied: \(reason)"
    }
}
