import Foundation

/// One file as a listing sees it: where it is below the folder, how big it is and when
/// it last changed. Either of the last two may be unknown, as for a file in iCloud Drive
/// that is not downloaded.
public struct ExportPlanFile: Equatable, Sendable {
    /// Below the folder, day first: "2026-11-14/drive-0815.gps.csv".
    public let path: String
    public let bytes: Int?
    public let modified: Date?

    public init(path: String, bytes: Int?, modified: Date?) {
        self.path = path
        self.bytes = bytes
        self.modified = modified
    }
}

/// Which of the recordings' files a chosen folder still needs, worked out from two
/// listings: the recordings' files in the app, and what the folder holds.
///
/// The folder mirrors the app's Documents folder, `<day>/<file>`. The app only ever adds
/// its recordings' own files there. Anything else in it (a report page the Mac side
/// writes, its notes in folders whose names start with `_`) is left out of the plan in
/// every role: it is never copied, and never counts as a copy.
public struct ExportPlan: Equatable, Sendable {

    /// The files to copy, a recording at a time, each recording's CSV after the files
    /// that go with it, so a recording is complete by the time its CSV shows up.
    public let copies: [ExportPlanFile]
    /// The finished recordings the listing holds.
    public let recordings: Int
    /// How many of them have at least one file still to copy.
    public let recordingsLeft: Int

    public init(copies: [ExportPlanFile], recordings: Int, recordingsLeft: Int) {
        self.copies = copies
        self.recordings = recordings
        self.recordingsLeft = recordingsLeft
    }

    /// How far a copy's modified date may trail the original's before the original
    /// counts as changed. File providers keep dates to the second, or coarser.
    public static let dateTolerance: TimeInterval = 2

    /// The plan. `source` is every file of every recording in the app, `folder` what the
    /// chosen folder holds (as listed, iCloud placeholders included), and `inProgress`
    /// the path of the CSV still being written, whose files are all left out.
    public static func make(source: [ExportPlanFile], folder: [ExportPlanFile], inProgress: String?) -> ExportPlan {
        var present: [String: ExportPlanFile] = [:]
        for file in folder {
            guard let path = presentPath(forListed: file.path) else { continue }
            if let earlier = present[path], earlier.path == path {
                // The file itself beats a placeholder for it, which says less.
                continue
            }
            present[path] = file
        }

        let skipped = inProgress.flatMap { recordingID(of: $0) }
        var recordings = Set<String>()
        var left = Set<String>()
        var copies: [ExportPlanFile] = []
        for file in source {
            guard isRecordingFile(file.path),
                  let recording = recordingID(of: file.path),
                  recording != skipped else { continue }
            recordings.insert(recording)
            if needsCopy(file, copy: present[file.path]) {
                copies.append(file)
                left.insert(recording)
            }
        }
        copies.sort { first, second in
            let firstID = recordingID(of: first.path) ?? ""
            let secondID = recordingID(of: second.path) ?? ""
            if firstID != secondID { return firstID < secondID }
            let firstIsCSV = isCSV(first.path)
            let secondIsCSV = isCSV(second.path)
            if firstIsCSV != secondIsCSV { return secondIsCSV }
            return first.path < second.path
        }
        return ExportPlan(copies: copies, recordings: recordings.count, recordingsLeft: left.count)
    }

    /// Whether one of the app's files should be copied over what the folder holds.
    ///
    /// It is copied when the folder lacks it, or holds an older version: the app's file
    /// has changed since the copy was made, or is a different size. A copy that is
    /// *newer* than the app's file was put there by someone else (the report tool can
    /// save a summary into the folder), and is left alone whatever its size: the app
    /// never overwrites what it did not write. Each copy is given its original's date,
    /// so a copy of the app's own is never the newer of the two.
    public static func needsCopy(_ file: ExportPlanFile, copy: ExportPlanFile?) -> Bool {
        guard let copy = copy else { return true }
        if let modified = file.modified, let copied = copy.modified {
            if copied.timeIntervalSince(modified) > dateTolerance {
                return false
            }
            if modified.timeIntervalSince(copied) > dateTolerance {
                return true
            }
        }
        if let bytes = file.bytes, let copied = copy.bytes, bytes != copied {
            return true
        }
        return false
    }

    /// Where a file goes below the folder: `<day>/<file name>`.
    public static func relativePath(day: String, fileName: String) -> String {
        day + "/" + fileName
    }

    /// The recording a file belongs to, "2026-11-14/drive-0815", from its path: the day
    /// and the file name up to its first dot. Nil for a path that is not `<day>/<file>`.
    public static func recordingID(of path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        guard let name = parts[1].split(separator: ".", omittingEmptySubsequences: false).first,
              !name.isEmpty else { return nil }
        return parts[0] + "/" + name
    }

    /// Whether the app may write a file at `path`: a visible file one day folder down
    /// that is not a report page and is not in one of the Mac side's own folders.
    public static func isRecordingFile(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let day = parts[0]
        let name = parts[1]
        guard !day.isEmpty, !name.isEmpty,
              !day.hasPrefix("_"), !day.hasPrefix("."),
              !name.hasPrefix("_"), !name.hasPrefix(".") else { return false }
        return !name.hasSuffix(reportSuffix)
    }

    /// The path a listed entry stands for: itself, or for an iCloud placeholder
    /// `<day>/.<name>.icloud` the file it stands in for. Nil for anything that is not
    /// a recording's file.
    public static func presentPath(forListed path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        var name = String(parts[1])
        if name.hasPrefix("."), name.hasSuffix(placeholderSuffix) {
            name = String(name.dropFirst().dropLast(placeholderSuffix.count))
        }
        let real = relativePath(day: String(parts[0]), fileName: name)
        return isRecordingFile(real) ? real : nil
    }

    /// The file name a copy is written under before it is moved into place: hidden, so
    /// a half-written file never shows, and never a name a recording's file could have.
    public static func temporaryName(for fileName: String) -> String {
        "." + fileName + ".pin16-partial"
    }

    private static let placeholderSuffix = ".icloud"
    private static let reportSuffix = ReportPage.fileName(for: "")

    private static func isCSV(_ path: String) -> Bool {
        guard let name = path.split(separator: "/").last else { return false }
        return name.lowercased().hasSuffix(".csv") && name.dropLast(4).firstIndex(of: ".") == nil
    }
}
