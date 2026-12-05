import Combine
import Foundation
import OBDCore

/// One capture kept on the phone: its CSV and, beside it, the sidecar that says how it
/// was made.
struct Recording: Identifiable, Equatable {
    let csv: URL
    let sidecar: URL
    /// The folder it is in, named for the day: "2026-12-05".
    let day: String
    /// The CSV's file name without the extension.
    let name: String
    /// Nil if the sidecar is missing or cannot be read.
    let meta: CaptureMeta?
    let bytes: Int

    var id: String { day + "/" + name }

    /// What to hand over when the recording is shared.
    var files: [URL] {
        meta == nil ? [csv] : [csv, sidecar]
    }
}

/// The recordings kept on the phone, and the owner's lists of blocks to record.
///
/// Recordings live in the app's Documents folder, one folder per day, so they also show
/// in the Files app (On My iPhone, Pin16) and a day's folder can be copied as it is.
@MainActor
final class RecordingStore: ObservableObject {

    /// Newest first.
    @Published private(set) var recordings: [Recording] = []
    /// The owner's own lists. The app's own blocks are always offered as well.
    @Published private(set) var lists: [CaptureList] = []
    /// The list last recorded with; nil is the app's own blocks.
    @Published var chosenList: UUID? {
        didSet {
            defaults.set(chosenList?.uuidString, forKey: Self.chosenKey)
        }
    }

    let folder: URL

    private let defaults: UserDefaults
    private static let listsKey = "captureLists"
    private static let chosenKey = "captureListChosen"

    init(folder: URL? = nil, defaults: UserDefaults = .standard) {
        self.folder = folder ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.listsKey),
           let saved = try? JSONDecoder().decode([CaptureList].self, from: data) {
            lists = saved
        }
        chosenList = defaults.string(forKey: Self.chosenKey).flatMap { UUID(uuidString: $0) }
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
            for csv in entries where csv.pathExtension.lowercased() == "csv" {
                let sidecar = CaptureWriter.sidecar(of: csv)
                let meta = (try? Data(contentsOf: sidecar)).flatMap { try? CaptureMeta(data: $0) }
                let bytes = (try? csv.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                found.append(Recording(
                    csv: csv,
                    sidecar: sidecar,
                    day: dayFolder.lastPathComponent,
                    name: csv.deletingPathExtension().lastPathComponent,
                    meta: meta,
                    bytes: bytes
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

    /// Deletes a recording's two files, and its day's folder once that is empty.
    func delete(_ recording: Recording) {
        let files = FileManager.default
        try? files.removeItem(at: recording.csv)
        try? files.removeItem(at: recording.sidecar)
        let dayFolder = recording.csv.deletingLastPathComponent()
        if let left = try? files.contentsOfDirectory(atPath: dayFolder.path), left.isEmpty {
            try? files.removeItem(at: dayFolder)
        }
        refresh()
    }

    // MARK: Block lists

    func list(_ id: UUID?) -> CaptureList? {
        lists.first { $0.id == id }
    }

    /// Adds a list, or replaces the one with the same id.
    func save(_ list: CaptureList) {
        if let index = lists.firstIndex(where: { $0.id == list.id }) {
            lists[index] = list
        } else {
            lists.append(list)
        }
        persist()
    }

    func deleteList(_ id: UUID) {
        lists.removeAll { $0.id == id }
        if chosenList == id {
            chosenList = nil
        }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(lists) {
            defaults.set(data, forKey: Self.listsKey)
        }
    }
}
