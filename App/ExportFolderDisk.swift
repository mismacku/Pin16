import Foundation
import OBDCore

/// Every call into Apple's file system that copying to the chosen folder needs: the
/// folder's bookmark, its security scope, listing it, and writing to it through a file
/// coordinator, since the folder belongs to a file provider such as iCloud Drive.
///
/// Nothing else in the feature touches the chosen folder. This is the part that cannot
/// run on Linux, so it is kept small and holds no decisions; `ExportPlan` makes those.
struct ExportFolderDisk: Sendable {

    /// The chosen folder, opened for one pass. Pass it to `close` when the pass is done.
    struct Opened: Sendable {
        let url: URL
        /// The bookmark made again, when the one kept had gone stale.
        let refreshedBookmark: Data?
        /// Whether the security scope was entered, and so must be left.
        fileprivate let accessing: Bool
    }

    /// Why the folder could not be used.
    enum Problem: Error, LocalizedError {
        case unreachable
        /// Something that is not a file sits where a recording's file should go.
        case notAFile(String)

        var errorDescription: String? {
            switch self {
            case .unreachable:
                return "The folder can't be reached."
            case .notAFile(let name):
                return "\(name) in the folder is not a file, so it was left alone."
            }
        }
    }

    /// A bookmark for a folder just picked in the system's folder picker, to open it
    /// again on later launches. iOS has no `.withSecurityScope`; a bookmark made inside
    /// the scope carries it.
    func bookmark(forPicked url: URL) throws -> Data {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Opens the folder a bookmark points at, entering its security scope.
    func open(bookmark: Data) throws -> Opened {
        var isStale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        } catch {
            throw Problem.unreachable
        }
        let accessing = url.startAccessingSecurityScopedResource()
        let reachable = (try? url.checkResourceIsReachable()) ?? false
        guard reachable else {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
            throw Problem.unreachable
        }
        var refreshed: Data?
        if isStale {
            refreshed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        return Opened(url: url, refreshedBookmark: refreshed, accessing: accessing)
    }

    /// Leaves the folder's security scope, balancing `open`.
    func close(_ opened: Opened) {
        if opened.accessing {
            opened.url.stopAccessingSecurityScopedResource()
        }
    }

    /// One of the app's own files, as a listing entry at `path`. Nil if it is gone.
    func describe(_ url: URL, as path: String) -> ExportPlanFile? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return nil
        }
        return ExportPlanFile(path: path, bytes: values.fileSize, modified: values.contentModificationDate)
    }

    /// What the folder holds in the given day folders, hidden files included, since an
    /// iCloud placeholder (`.<name>.icloud`) is one. Nothing else in the folder is read.
    func listing(of folder: URL, days: [String]) -> [ExportPlanFile] {
        var found: [ExportPlanFile] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(readingItemAt: folder, options: .immediatelyAvailableMetadataOnly, error: &coordinationError) { (target: URL) in
            let files = FileManager.default
            let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
            for day in days {
                let dayFolder = target.appendingPathComponent(day, isDirectory: true)
                guard let entries = try? files.contentsOfDirectory(at: dayFolder, includingPropertiesForKeys: keys, options: []) else {
                    continue
                }
                for entry in entries {
                    let values = try? entry.resourceValues(forKeys: Set(keys))
                    guard values?.isRegularFile ?? true else { continue }
                    let name = entry.lastPathComponent
                    var bytes = values?.fileSize
                    var modified = values?.contentModificationDate
                    if name.hasPrefix("."), name.hasSuffix(".icloud") {
                        // A placeholder's own size and date are its own, not the file's.
                        bytes = Self.placeholderSize(entry)
                        modified = nil
                    }
                    found.append(ExportPlanFile(path: ExportPlan.relativePath(day: day, fileName: name), bytes: bytes, modified: modified))
                }
            }
        }
        return found
    }

    /// Copies one of the app's files into the folder at `destination`. The copy is
    /// written under a hidden name in the same day folder and then moved into place, so
    /// a half-written file never sits under the real name.
    func copy(_ source: URL, to destination: URL) throws {
        let files = FileManager.default
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var copyError: Error?

        let dayFolder = destination.deletingLastPathComponent()
        coordinator.coordinate(writingItemAt: dayFolder, options: .forMerging, error: &coordinationError) { (target: URL) in
            do {
                try files.createDirectory(at: target, withIntermediateDirectories: true)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError {
            throw error
        }
        if let error = copyError {
            throw error
        }

        let modified = (try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        coordinator.coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { (target: URL) in
            let temporary = target.deletingLastPathComponent()
                .appendingPathComponent(ExportPlan.temporaryName(for: target.lastPathComponent))
            do {
                // A leftover under the hidden name is a copy of this app's that was cut short.
                if files.fileExists(atPath: temporary.path) {
                    try files.removeItem(at: temporary)
                }
                try files.copyItem(at: source, to: temporary)
                if let modified = modified {
                    // The copy carries the original's date, so the next pass sees them as one.
                    try? files.setAttributes([.modificationDate: modified], ofItemAtPath: temporary.path)
                }
                var isFolder: ObjCBool = false
                if files.fileExists(atPath: target.path, isDirectory: &isFolder) {
                    // The listing only knows files. A folder under a recording file's
                    // name is not the app's, and replacing it would delete what is in it.
                    if isFolder.boolValue {
                        throw Problem.notAFile(target.lastPathComponent)
                    }
                    _ = try files.replaceItemAt(target, withItemAt: temporary)
                } else {
                    try files.moveItem(at: temporary, to: target)
                }
            } catch {
                try? files.removeItem(at: temporary)
                copyError = error
            }
        }
        if let error = coordinationError {
            throw error
        }
        if let error = copyError {
            throw error
        }
    }

    /// The size of the file an iCloud placeholder stands for, which the placeholder keeps
    /// as a property list. Nil if it cannot be read.
    private static func placeholderSize(_ placeholder: URL) -> Int? {
        guard let data = try? Data(contentsOf: placeholder),
              let list = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let values = list as? [String: Any] else { return nil }
        return (values["NSURLFileSizeKey"] as? NSNumber)?.intValue
    }
}
