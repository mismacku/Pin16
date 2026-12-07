import Combine
import Foundation
import OBDCore

/// Makes each recording's summary (see `DriveSummary`) and keeps them at hand.
///
/// When a recording ends, its summary is made off the main thread, saved beside it as
/// `<name>.summary.json`, and the list of recordings is read again so the new side file
/// is part of the recording (and copied with it). A recording opened later that has no
/// summary, or one made by an older version, gets one the same way the first time it is
/// asked for. A saved summary from before misfires were kept, of a recording that read
/// the misfire monitor, has them filled in from the recording and is saved again; the
/// rest of it stays as it was made. Summaries are kept in memory by recording id once
/// made or read, and forgotten when their recording leaves the list.
///
/// With `-samplesummary` every recording shows `DriveSummary.sample` and nothing is
/// written.
@MainActor
final class SummaryStore: ObservableObject {

    /// Summaries made or read so far, by recording id ("2026-12-05/drive-0940").
    @Published private(set) var summaries: [String: DriveSummary] = [:]

    private weak var model: AppModel?
    private weak var recordings: RecordingStore?
    private weak var settings: AppSettings?
    private var subscriptions: Set<AnyCancellable> = []
    /// The recording under way, as last heard. `@Published` sends before the property
    /// changes, so the sink keeps the value it is given rather than reading the model.
    private var current: AppModel.RecordingStatus?
    /// Summaries being worked out, by recording id, so a recording is never summarised
    /// twice at once (when it ends and its page opens at the same moment, say).
    private var making: [String: Task<DriveSummary?, Never>] = [:]

    private let sample: Bool

    init(sample: Bool = LaunchOptions().sampleSummary) {
        self.sample = sample
    }

    func attach(to model: AppModel, recordings: RecordingStore, settings: AppSettings) {
        guard self.model == nil else { return }
        self.model = model
        self.recordings = recordings
        self.settings = settings

        model.$recording
            .sink { [weak self] (status: AppModel.RecordingStatus?) in
                self?.recordingChanged(status)
            }
            .store(in: &subscriptions)
        recordings.$recordings
            .sink { [weak self] (list: [Recording]) in
                self?.forget(allBut: list)
            }
            .store(in: &subscriptions)
    }

    /// The recording's summary: the one saved beside it, or one made now and saved.
    func summary(for recording: Recording) async -> DriveSummary? {
        if sample {
            return DriveSummary.sample
        }
        return await summary(csv: recording.csv, id: recording.id)
    }

    // MARK: Following the model

    private func recordingChanged(_ status: AppModel.RecordingStatus?) {
        if let status = status {
            current = status
            return
        }
        guard let ended = current else { return }
        current = nil
        guard !sample else { return }
        // The model clears `recording` on its way through `stopRecording`, before the
        // file has been finished. A task on the main actor runs only after that call has
        // returned, so the file is complete by the time it is read.
        Task { @MainActor [weak self] in
            _ = await self?.summary(csv: ended.csv, id: Self.id(of: ended.csv))
        }
    }

    /// Drops the summaries of recordings no longer in the list.
    private func forget(allBut list: [Recording]) {
        let kept = Set(list.map(\.id))
        let gone = summaries.keys.filter { (id: String) -> Bool in !kept.contains(id) }
        for id in gone {
            summaries[id] = nil
        }
    }

    // MARK: Making

    private func summary(csv: URL, id: String) async -> DriveSummary? {
        if let known = summaries[id] {
            return known
        }
        if let task = making[id] {
            return await task.value
        }
        // A recording still being written has no summary yet.
        if let under = model?.recording, under.csv.standardizedFileURL == csv.standardizedFileURL {
            return nil
        }
        guard let model = model else { return nil }
        let rules = model.rules
        let pedal = settings?.pedalRange ?? .standard
        let fuelCorrection = settings?.fuelCorrection ?? 1
        let work = Task.detached(priority: .userInitiated) { () -> (summary: DriveSummary, made: Bool)? in
            SummaryStore.loadOrMake(csv: csv, rules: rules, pedal: pedal, fuelCorrection: fuelCorrection)
        }
        let task = Task { @MainActor [weak self] () -> DriveSummary? in
            let result = await work.value
            guard let self = self else { return result?.summary }
            self.making[id] = nil
            guard let result = result else { return nil }
            self.summaries[id] = result.summary
            if result.made {
                // The new side file belongs to the recording: read the list again so it
                // is shared, deleted and copied with it.
                self.recordings?.refresh()
            }
            return result.summary
        }
        making[id] = task
        return await task.value
    }

    /// The summary saved beside `csv` if it is there and current; otherwise one made now
    /// and saved. A saved one without the misfires its recording holds gets them filled
    /// in and is saved again: the file is the app's own, and the copy in the owner's
    /// folder follows because the file here is then newer. `made` is true when a file
    /// was written. Nil when the recording cannot be read.
    nonisolated static func loadOrMake(csv: URL, rules: Rules, pedal: PedalRange,
                                       fuelCorrection: Double) -> (summary: DriveSummary, made: Bool)? {
        if let saved = DriveSummary.saved(beside: csv) {
            guard saved.lacksMisfires,
                  let filled = try? saved.fillingInMisfires(csv: csv, rules: rules),
                  filled.misfires != nil else {
                return (saved, false)
            }
            // Shown even if it cannot be saved; it is filled in again the next time.
            let written = (try? filled.save(beside: csv)) != nil
            return (filled, written)
        }
        guard let summary = try? DriveSummary.make(csv: csv, rules: rules, pedal: pedal, fuelCorrection: fuelCorrection) else {
            return nil
        }
        // Shown even if it cannot be saved; it is made again the next time.
        let saved = (try? summary.save(beside: csv)) != nil
        return (summary, saved)
    }

    /// A recording's id from its CSV, as `Recording.id` has it: "<day>/<name>".
    nonisolated static func id(of csv: URL) -> String {
        csv.deletingLastPathComponent().lastPathComponent + "/" + csv.deletingPathExtension().lastPathComponent
    }
}
