import Foundation
import OBDCore

/// One pass of copying to the chosen folder, run off the main thread: open the folder,
/// list both sides, work out the plan, copy what it names, and say how it went.
struct ExportFolderPass: Sendable {

    /// One of the app's files and where it goes below the folder.
    struct Source: Sendable {
        let url: URL
        let path: String
    }

    /// How a pass went.
    struct Outcome: Sendable {
        /// Finished recordings, and how many still lack a file; nil if the folder could
        /// not be opened, so nothing is known.
        var recordings: Int?
        var recordingsLeft: Int
        /// The last problem in words, nil if there was none.
        var problem: String?
        /// A fresh bookmark to keep in place of a stale one.
        var refreshedBookmark: Data?
    }

    let bookmark: Data
    let sources: [Source]
    /// The CSV still being written, as a path below the folder.
    let inProgress: String?
    let disk: ExportFolderDisk

    /// Runs the pass. `progress` hears how many recordings are left before each copy.
    func run(progress: @escaping @Sendable (Int) async -> Void) async -> Outcome {
        let opened: ExportFolderDisk.Opened
        do {
            opened = try disk.open(bookmark: bookmark)
        } catch {
            return Outcome(recordings: nil, recordingsLeft: 0, problem: ExportPlanStatus.unreachable, refreshedBookmark: nil)
        }
        defer {
            disk.close(opened)
        }

        var urls: [String: URL] = [:]
        var listed: [ExportPlanFile] = []
        for source in sources {
            urls[source.path] = source.url
            if let file = disk.describe(source.url, as: source.path) {
                listed.append(file)
            }
        }
        let days = Set(listed.compactMap { (file: ExportPlanFile) -> String? in
            file.path.split(separator: "/").first.map(String.init)
        })
        let present = disk.listing(of: opened.url, days: days.sorted())
        let plan = ExportPlan.make(source: listed, folder: present, inProgress: inProgress)

        var problem: String?
        var failed = Set<String>()
        for (index, file) in plan.copies.enumerated() {
            let waiting = plan.copies[index...].compactMap { ExportPlan.recordingID(of: $0.path) }
            await progress(Set(waiting).union(failed).count)
            guard let source = urls[file.path] else { continue }
            let destination = opened.url.appendingPathComponent(file.path, isDirectory: false)
            do {
                try disk.copy(source, to: destination)
            } catch {
                if let recording = ExportPlan.recordingID(of: file.path) {
                    failed.insert(recording)
                }
                problem = ExportPlanStatus.fileProblem(fileName: source.lastPathComponent, reason: error.localizedDescription)
            }
        }
        return Outcome(
            recordings: plan.recordings,
            recordingsLeft: failed.count,
            problem: problem,
            refreshedBookmark: opened.refreshedBookmark
        )
    }
}
