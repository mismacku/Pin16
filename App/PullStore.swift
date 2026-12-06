import Combine
import Foundation
import OBDCore

/// One pull as the screens list it: its report and the recording it came from.
struct FoundPull: Identifiable, Hashable, Sendable {
    /// The recording's id and the pull's place in it: "2026-12-05/drive-0940#1".
    let id: String
    let recordingName: String
    let day: String
    /// When the recording started, "2026-12-05 09:40", or the day alone without a sidecar.
    let started: String
    /// The pull's number within its recording, from 1.
    let number: Int
    let report: PullReport

    static func == (lhs: FoundPull, rhs: FoundPull) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// "drive-0940, pull 2".
    var title: String {
        recordingName + ", pull \(number)"
    }
}

/// One recording's pulls, for the list's sections.
struct RecordingPulls: Identifiable, Sendable {
    let id: String
    let name: String
    let day: String
    let started: String
    let pulls: [FoundPull]
}

/// Finds the pulls in the recordings, off the main thread, and keeps each recording's
/// result in the app's Caches folder, so the list is quick the second time it opens.
///
/// A cached result is used only while the recording's file is the same (its name, size
/// and modification date), the fuel correction in Settings is the same, and the report
/// is in the same form; otherwise the recording is read again. Made by the Pulls screen;
/// it is not shared by the app.
@MainActor
final class PullStore: ObservableObject {

    /// Newest recording first, only those with pulls.
    @Published private(set) var recordings: [RecordingPulls] = []
    @Published private(set) var isLoading = false
    /// Recordings that could not be read, by name.
    @Published private(set) var unreadable: [String] = []
    /// The list has been worked out at least once.
    @Published private(set) var hasLoaded = false

    /// Changes whenever the form of `PullReport` or how it is worked out changes, so a
    /// result cached by an older version is not used.
    nonisolated private static let formatVersion = 2

    private let cacheFolder: URL?

    init(cacheFolder: URL? = nil) {
        if let folder = cacheFolder {
            self.cacheFolder = folder
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            self.cacheFolder = caches?.appendingPathComponent("Pulls", isDirectory: true)
        }
    }

    /// Every pull, in the order the list shows them.
    var allPulls: [FoundPull] {
        recordings.flatMap(\.pulls)
    }

    /// Finds the pulls of `list` (newest first, as `RecordingStore` keeps it).
    func load(_ list: [Recording], rules: Rules, fuelCorrection: Double, pedal: PedalRange) async {
        isLoading = true
        let folder = cacheFolder
        let task = Task.detached(priority: .userInitiated) { () -> (found: [RecordingPulls], failed: [String]) in
            var found: [RecordingPulls] = []
            var failed: [String] = []
            for recording in list {
                let source = Source(recording: recording)
                do {
                    let reports = try PullStore.reports(
                        of: source, rules: rules, fuelCorrection: fuelCorrection, pedal: pedal, cacheFolder: folder
                    )
                    if !reports.isEmpty {
                        found.append(PullStore.entry(id: recording.id, name: recording.name, day: recording.day,
                                                     started: source.started, reports: reports))
                    }
                } catch {
                    failed.append(recording.name)
                }
            }
            return (found, failed)
        }
        let result = await task.value
        recordings = result.found
        unreadable = result.failed
        isLoading = false
        hasLoaded = true
    }

    /// Made-up pulls from the demo's drive, in place of the recordings': a cool morning
    /// and, the day before, a hot afternoon, newest first as the list goes. Worked out in memory and never written anywhere.
    func loadSamples(rules: Rules, fuelCorrection: Double) async {
        isLoading = true
        let task = Task.detached(priority: .userInitiated) { () -> [RecordingPulls] in
            let samples: [(name: String, started: String, tune: DemoDrive.Tune)] = [
                ("demo-cool-morning", "2026-12-06 07:45", .standard),
                ("demo-hot-afternoon", "2026-12-05 15:20", .hotDay),
            ]
            var found: [RecordingPulls] = []
            for sample in samples {
                guard let reading = try? DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules, tune: sample.tune) else {
                    continue
                }
                // The demo's pedal reads as `PedalRange.standard` has it, whatever the truck's is set to.
                let reports = PullFinder.reports(in: reading, rules: rules, fuelCorrection: fuelCorrection, pedal: .standard)
                found.append(PullStore.entry(id: "sample/" + sample.name, name: sample.name, day: String(sample.started.prefix(10)),
                                             started: sample.started, reports: reports))
            }
            return found
        }
        recordings = await task.value
        unreadable = []
        isLoading = false
        hasLoaded = true
    }

    // MARK: Working out, off the main thread

    /// What is needed of a recording away from the main thread.
    private struct Source: Sendable {
        let csv: URL
        let sidecar: URL
        let id: String
        let started: String

        init(recording: Recording) {
            csv = recording.csv
            sidecar = recording.sidecar
            id = recording.id
            if let meta = recording.meta {
                // started is "2026-12-05T13:40:02.512000-07:00".
                started = String(meta.started.prefix(10)) + " " + String(meta.started.dropFirst(11).prefix(5))
            } else {
                started = recording.day
            }
        }
    }

    /// What a cached result was worked out from, and the result.
    private struct Cached: Codable {
        let key: String
        let reports: [PullReport]
    }

    nonisolated private static func entry(id: String, name: String, day: String, started: String,
                                          reports: [PullReport]) -> RecordingPulls {
        var pulls: [FoundPull] = []
        for (index, report) in reports.enumerated() {
            pulls.append(FoundPull(id: id + "#\(index + 1)", recordingName: name, day: day, started: started,
                                   number: index + 1, report: report))
        }
        return RecordingPulls(id: id, name: name, day: day, started: started, pulls: pulls)
    }

    /// The recording's reports, from the cache when it still fits the file.
    nonisolated private static func reports(of source: Source, rules: Rules, fuelCorrection: Double,
                                            pedal: PedalRange, cacheFolder: URL?) throws -> [PullReport] {
        let values = try? source.csv.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize ?? -1
        let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(formatVersion)|\(source.id)|\(size)|\(modified)|\(fuelCorrection)|\(pedal.released)|\(pedal.floored)"
        let file = cacheFolder?.appendingPathComponent(cacheName(for: source.id))

        if let file = file, let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(Cached.self, from: data), cached.key == key {
            return cached.reports
        }

        let reading = try CaptureReading.load(csv: source.csv, sidecar: source.sidecar)
        let reports = PullFinder.reports(in: reading, rules: rules, fuelCorrection: fuelCorrection, pedal: pedal)
        if let file = file, let folder = cacheFolder,
           let data = try? JSONEncoder().encode(Cached(key: key, reports: reports)) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return reports
    }

    /// A file name for a recording's cached result: its day and name, with anything but
    /// letters, digits, dashes and dots made an underscore.
    nonisolated private static func cacheName(for id: String) -> String {
        var name = ""
        for scalar in id.unicodeScalars {
            let isPlain = (scalar.value < 128 && CharacterSet.alphanumerics.contains(scalar)) || scalar == "-" || scalar == "."
            name.unicodeScalars.append(isPlain ? scalar : "_")
        }
        return name + ".json"
    }
}
