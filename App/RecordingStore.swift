import Combine
import Foundation
import OBDCore

/// One capture kept on the phone: its CSV and, beside it, the sidecar that says how it
/// was made.
struct Recording: Identifiable, Hashable {
    let csv: URL
    let sidecar: URL
    /// The folder it is in, named for the day: "2026-12-05".
    let day: String
    /// The CSV's file name without the extension.
    let name: String
    /// Nil if the sidecar is missing or cannot be read.
    let meta: CaptureMeta?
    let bytes: Int
    /// How many marks the file beside it holds, counted when the list was read, so the
    /// list need not open a file to show it.
    let markCount: Int

    var id: String { day + "/" + name }

    /// Hashed by where it is; two recordings that are equal are in the same place.
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// Everything that belongs to the recording, the CSV first: its sidecar and any
    /// file beside it named `<name>.<something>`, such as a GPS track. This is what is
    /// shared, and what is deleted.
    let files: [URL]

    /// The GPS track recorded beside it, `<name>.gps.csv`, if there is one.
    var track: URL? {
        files.first { $0.lastPathComponent == name + ".gps.csv" }
    }

    /// The marks made while it was recorded, `<name>.marks.csv`, if there are any.
    var marks: URL? {
        let fileName = MarkLogFormat.url(beside: csv).lastPathComponent
        return files.first { $0.lastPathComponent == fileName }
    }

    /// Reads the CSV and its sidecar, for playing back and drawing.
    func read() throws -> CaptureReading {
        try CaptureReading.load(csv: csv, sidecar: sidecar)
    }
}

/// The recordings kept on the phone, and what the owner has ticked to record.
///
/// Recordings live in the app's Documents folder, one folder per day, so they also show
/// in the Files app (On My iPhone, Pin16) and a day's folder can be copied as it is.
@MainActor
final class RecordingStore: ObservableObject {

    /// Newest first.
    @Published private(set) var recordings: [Recording] = []
    /// The groups ticked for the next recording (see `CaptureGroups`).
    @Published var chosenGroups: Set<String> {
        didSet {
            defaults.set(chosenGroups.sorted(), forKey: Self.groupsKey)
        }
    }

    let folder: URL

    private let defaults: UserDefaults
    private static let groupsKey = "captureGroups"

    init(folder: URL? = nil, defaults: UserDefaults = .standard) {
        self.folder = folder ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.defaults = defaults
        if let saved = defaults.stringArray(forKey: Self.groupsKey) {
            let known = Set(CaptureGroups.all.map(\.id))
            chosenGroups = Set(saved).intersection(known)
        } else {
            chosenGroups = CaptureGroups.standard
        }
        refresh()
    }

    // MARK: Recordings

    /// The folder a recording started at `date` goes in.
    func directory(for date: Date) -> URL {
        folder.appendingPathComponent(CaptureFormat.day(date, timeZone: .current), isDirectory: true)
    }

    /// The days that have recordings, newest first.
    var days: [String] {
        var seen = Set<String>()
        return recordings.map(\.day).filter { seen.insert($0).inserted }
    }

    func recordings(on day: String) -> [Recording] {
        recordings.filter { $0.day == day }
    }

    /// Reads the folder again: after a recording ends, or files were added or removed in
    /// the Files app.
    func refresh() {
        let files = FileManager.default
        var found: [Recording] = []
        let dayFolders = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for dayFolder in dayFolders {
            let entries = (try? files.contentsOfDirectory(at: dayFolder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            // A capture is a CSV with one dot in its name; `<name>.gps.csv` and the like
            // are files that go with one.
            for csv in entries where csv.pathExtension.lowercased() == "csv"
                && !csv.deletingPathExtension().lastPathComponent.contains(".") {
                let sidecar = CaptureWriter.sidecar(of: csv)
                let meta = (try? Data(contentsOf: sidecar)).flatMap { try? CaptureMeta(data: $0) }
                let bytes = (try? csv.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                let name = csv.deletingPathExtension().lastPathComponent
                let others = entries
                    .filter { $0 != csv && $0.lastPathComponent.hasPrefix(name + ".") }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                found.append(Recording(
                    csv: csv,
                    sidecar: sidecar,
                    day: dayFolder.lastPathComponent,
                    name: name,
                    meta: meta,
                    bytes: bytes,
                    markCount: MarkDisplay.count(beside: csv),
                    files: [csv] + others
                ))
            }
        }
        // Newest first: by day, then by when it started, then by name.
        found.sort { first, second in
            if first.day != second.day { return first.day > second.day }
            let firstStart = first.meta?.started ?? ""
            let secondStart = second.meta?.started ?? ""
            if firstStart != secondStart { return firstStart > secondStart }
            return first.name > second.name
        }
        if found != recordings {
            recordings = found
        }
    }

    /// Deletes a recording's files, and its day's folder once that is empty.
    func delete(_ recording: Recording) {
        let files = FileManager.default
        for file in recording.files {
            try? files.removeItem(at: file)
        }
        let dayFolder = recording.csv.deletingLastPathComponent()
        if let left = try? files.contentsOfDirectory(atPath: dayFolder.path), left.isEmpty {
            try? files.removeItem(at: dayFolder)
        }
        refresh()
    }

    // MARK: What to record

    /// The blocks the ticked groups add up to, in column order.
    var chosenPolls: [Poll] {
        CaptureGroups.polls(for: chosenGroups)
    }

    /// The ticked groups in words, for the capture's sidecar.
    var chosenSummary: String {
        CaptureGroups.summary(of: chosenGroups)
    }
}
