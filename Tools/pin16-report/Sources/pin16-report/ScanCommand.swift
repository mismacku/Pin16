import Foundation
import OBDCore

/// `scan`: every recording under a folder, and what it has beside it. This is how a
/// scheduled job finds the drives that still need a report page.
enum ScanCommand {

    /// One recording as `scan --json` lists it. Every key is always present, with null
    /// where a value is not known, so a script can read it without checking for keys.
    struct Entry: Encodable {
        /// The CSV's full path. For a recording not yet downloaded, where it will be.
        var path: String
        /// The name of the folder it is in: the day, "2026-12-06", for the app's layout.
        var day: String
        var name: String
        /// False when iCloud Drive holds only a placeholder for the CSV: it cannot be
        /// read until it is downloaded.
        var downloaded: Bool
        /// From the sidecar; null when the sidecar is missing, unreadable or not downloaded.
        var started: String?
        var finishedCleanly: Bool?
        var bytes: Int?
        /// A summary beside it made by this version of the arithmetic.
        var hasCurrentSummary: Bool
        var hasReport: Bool
        /// The report page is older than the recording or its summary.
        var reportOutdated: Bool
        /// No report page, or an outdated one.
        var needsReport: Bool
        /// The recording's files that are only placeholders, by name.
        var notDownloaded: [String]

        enum CodingKeys: String, CodingKey {
            case path, day, name, downloaded, started, finishedCleanly, bytes
            case hasCurrentSummary, hasReport, reportOutdated, needsReport, notDownloaded
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path, forKey: .path)
            try container.encode(day, forKey: .day)
            try container.encode(name, forKey: .name)
            try container.encode(downloaded, forKey: .downloaded)
            try container.encode(started, forKey: .started)
            try container.encode(finishedCleanly, forKey: .finishedCleanly)
            try container.encode(bytes, forKey: .bytes)
            try container.encode(hasCurrentSummary, forKey: .hasCurrentSummary)
            try container.encode(hasReport, forKey: .hasReport)
            try container.encode(reportOutdated, forKey: .reportOutdated)
            try container.encode(needsReport, forKey: .needsReport)
            try container.encode(notDownloaded, forKey: .notDownloaded)
        }
    }

    static func run(_ arguments: [String]) throws {
        let options = try Arguments(arguments, flags: ["--json", "--needs-report"])
        let folder = URL(fileURLWithPath: try options.single("folder")).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ToolError(description: "\(folder.path) is not a folder")
        }

        var entries = try scan(folder)
        if options.has("--needs-report") {
            entries = entries.filter(\.needsReport)
        }
        if options.has("--json") {
            emit(try ToolFiles.json(entries))
        } else {
            emit(table(entries))
        }
    }

    /// The recordings directly in `folder` and in the folders inside it, oldest first.
    static func scan(_ folder: URL) throws -> [Entry] {
        let files = FileManager.default
        let top: [URL]
        do {
            top = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
        } catch {
            throw ToolError(description: "could not read \(folder.path): \(error.localizedDescription)")
        }
        var found = recordings(in: folder, entries: top)
        for inner in top {
            let name = inner.lastPathComponent
            // The Mac side keeps its own notes in folders starting with "_"; "." is hidden.
            guard !name.hasPrefix("_"), !name.hasPrefix("."),
                  (try? inner.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            let entries = (try? files.contentsOfDirectory(at: inner, includingPropertiesForKeys: nil)) ?? []
            found += recordings(in: inner, entries: entries)
        }
        found.sort { first, second in
            if first.day != second.day { return first.day < second.day }
            let firstStart = first.started ?? ""
            let secondStart = second.started ?? ""
            if firstStart != secondStart { return firstStart < secondStart }
            return first.name < second.name
        }
        return found
    }

    /// The recordings among one folder's entries: a CSV with one dot in its name, as the
    /// app defines one, or iCloud's placeholder for such a CSV.
    static func recordings(in folder: URL, entries: [URL]) -> [Entry] {
        var names: [String: Bool] = [:]
        for entry in entries {
            var fileName = entry.lastPathComponent
            var downloaded = true
            if fileName.hasPrefix("."), fileName.hasSuffix(".icloud") {
                fileName = String(fileName.dropFirst().dropLast(".icloud".count))
                downloaded = false
            } else if fileName.hasPrefix(".") {
                continue
            }
            let url = URL(fileURLWithPath: fileName)
            guard url.pathExtension.lowercased() == "csv" else { continue }
            let name = url.deletingPathExtension().lastPathComponent
            guard !name.isEmpty, !name.contains(".") else { continue }
            // A downloaded copy wins over a placeholder left beside it.
            names[name] = (names[name] ?? false) || downloaded
        }
        return names.map { name, downloaded in
            entry(folder: folder, name: name, downloaded: downloaded)
        }
    }

    static func entry(folder: URL, name: String, downloaded: Bool) -> Entry {
        let csv = folder.appendingPathComponent(name + ".csv")
        let sidecar = CaptureWriter.sidecar(of: csv)
        let summaryURL = DriveSummary.url(beside: csv)
        let report = folder.appendingPathComponent(ReportPage.fileName(for: name))

        var notDownloaded: [String] = []
        for file in [csv, sidecar, summaryURL, report] where state(file) == .placeholder {
            notDownloaded.append(file.lastPathComponent)
        }

        let meta = (try? Data(contentsOf: sidecar)).flatMap { try? CaptureMeta(data: $0) }
        let bytes = downloaded ? ToolFiles.size(csv) : placeholderSize(csv)
        let hasReport = state(report) != .absent

        // Outdated only when both times are known: a placeholder's time is iCloud's.
        var outdated = false
        if let reportTime = ToolFiles.modified(report), state(report) == .present {
            for source in [csv, summaryURL] {
                if let sourceTime = ToolFiles.modified(source), sourceTime > reportTime {
                    outdated = true
                }
            }
        }

        return Entry(
            path: csv.path,
            day: folder.lastPathComponent,
            name: name,
            downloaded: downloaded,
            started: meta?.started,
            finishedCleanly: meta.map { $0.finished != nil },
            bytes: bytes,
            hasCurrentSummary: SummaryFiles.current(beside: csv) != nil,
            hasReport: hasReport,
            reportOutdated: outdated,
            needsReport: !hasReport || outdated,
            notDownloaded: notDownloaded
        )
    }

    enum FileState {
        case present
        case placeholder
        case absent
    }

    static func state(_ url: URL) -> FileState {
        if FileManager.default.fileExists(atPath: url.path) { return .present }
        if FileManager.default.fileExists(atPath: ToolFiles.placeholder(for: url).path) { return .placeholder }
        return .absent
    }

    /// The size iCloud's placeholder records for the file it stands in for, if it says.
    static func placeholderSize(_ url: URL) -> Int? {
        guard let data = try? Data(contentsOf: ToolFiles.placeholder(for: url)),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return (list["NSURLFileSizeKey"] as? NSNumber)?.intValue
    }

    /// The entries as a table for reading in a terminal.
    static func table(_ entries: [Entry]) -> String {
        guard !entries.isEmpty else { return "No recordings found." }
        var lines = ["day         name                    started                  clean  bytes        summary  report"]
        for entry in entries {
            let clean = entry.finishedCleanly.map { $0 ? "yes" : "no" } ?? "?"
            let bytes = entry.downloaded ? entry.bytes.map(String.init) ?? "?" : "in iCloud"
            let report = !entry.hasReport ? "none" : (entry.reportOutdated ? "outdated" : "yes")
            lines.append([
                pad(entry.day, 11), pad(entry.name, 23), pad(entry.started.map { String($0.prefix(19)) } ?? "?", 24),
                pad(clean, 6), pad(bytes, 12), pad(entry.hasCurrentSummary ? "yes" : "no", 8), report,
            ].joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }

    static func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
    }
}
