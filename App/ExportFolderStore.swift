import Combine
import Foundation
import OBDCore

/// Copies finished recordings to a folder the owner has chosen, such as one in iCloud
/// Drive.
///
/// The folder is chosen once in the system's folder picker and kept as a bookmark. A
/// pass copies whatever the folder lacks or holds an older version of (see `ExportPlan`)
/// whenever the recordings change, when a recording ends, and when the app comes to the
/// front. Passes run one at a time off the main thread; a call during one asks for one
/// more pass after it. Nothing in the folder is ever deleted, and the recording still
/// being written is left until it ends.
///
/// A pass first sees that each recording has its summary (see `SummaryStore`), so a
/// recording reaches the folder whole, and the summary in the folder is always the
/// phone's own, made with the owner's settings, before anything on the other side
/// looks at the recording.
@MainActor
final class ExportFolderStore: ObservableObject {

    /// The chosen folder's name, nil when none is chosen.
    @Published private(set) var folderName: String?
    /// Where copying stands, in one line.
    @Published private(set) var status: ExportPlanStatus

    private let sample: Bool
    private let defaults: UserDefaults
    private let disk: ExportFolderDisk
    private var subscriptions = Set<AnyCancellable>()
    private var isAttached = false

    /// The recordings as last published, and the CSV being written, if any. Both are
    /// kept from what the publishers hand over, as a publisher speaks just before the
    /// property it belongs to changes.
    private var recordings: [Recording] = []
    private var inProgress: URL?
    /// Makes a recording's summary when it has none. Not kept alive by this store.
    private weak var summaries: SummaryStore?
    /// The recordings a summary has been asked for, so one that cannot be made (a file
    /// that cannot be read) is not asked for again on every pass.
    private var summaryAsked = Set<String>()

    private var isCopying = false
    private var wantsAnotherPass = false
    /// Counts choices of folder, so a pass that began before one does not report after it.
    private var generation = 0
    private var recordingCount: Int?
    private var recordingsLeft = 0
    private var problem: String?

    private static let bookmarkKey = "exportFolderBookmark"
    private static let nameKey = "exportFolderName"

    /// With `sample` (the `-sampleexport` launch argument) the store shows a folder with
    /// every recording copied, and touches no bookmark and no file.
    init(sample: Bool = LaunchOptions().sampleExport, defaults: UserDefaults = .standard, disk: ExportFolderDisk = ExportFolderDisk()) {
        self.sample = sample
        self.defaults = defaults
        self.disk = disk
        status = ExportPlanStatus.line(folderChosen: false, recordings: nil, recordingsLeft: 0, copying: false, problem: nil)
        if sample {
            folderName = "Pin16Logs"
            recordingCount = 14
        } else if defaults.data(forKey: Self.bookmarkKey) != nil {
            folderName = defaults.string(forKey: Self.nameKey) ?? "Chosen folder"
        }
        updateStatus()
    }

    func attach(to model: AppModel, recordings: RecordingStore, summaries: SummaryStore? = nil) {
        guard !isAttached, !sample else { return }
        self.summaries = summaries
        self.recordings = recordings.recordings
        inProgress = model.recording?.csv
        recordings.$recordings
            .sink { [weak self] (list: [Recording]) in
                guard let self = self else { return }
                self.recordings = list
                if self.isAttached {
                    self.sync()
                }
            }
            .store(in: &subscriptions)
        model.$recording
            .sink { [weak self, weak recordings] (status: AppModel.RecordingStatus?) in
                guard let self = self else { return }
                let ended = self.inProgress != nil && status == nil
                self.inProgress = status?.csv
                guard ended, self.isAttached else { return }
                // The model is still finishing the recording's files when it says the
                // recording has ended, so the list is read once it is done.
                Task { @MainActor [weak self] in
                    recordings?.refresh()
                    self?.sync()
                }
            }
            .store(in: &subscriptions)
        isAttached = true
        sync()
    }

    /// Copies whatever the chosen folder still lacks. Safe to call often.
    func sync() {
        guard !sample, defaults.data(forKey: Self.bookmarkKey) != nil else { return }
        guard !isCopying else {
            wantsAnotherPass = true
            return
        }
        isCopying = true
        updateStatus()

        let passGeneration = generation
        Task { [weak self] in
            await self?.makeMissingSummaries()
            self?.startPass(generation: passGeneration)
        }
    }

    /// Asks for the summary of each finished recording that has none beside it, one at a
    /// time. A summary saved reads the list of recordings again, so by the time this
    /// returns the list this store holds has the new files in it.
    private func makeMissingSummaries() async {
        guard let summaries = summaries else { return }
        for recording in recordings {
            guard !summaryAsked.contains(recording.id) else { continue }
            if let writing = inProgress, writing.standardizedFileURL == recording.csv.standardizedFileURL {
                continue
            }
            let summaryName = DriveSummary.url(beside: recording.csv).lastPathComponent
            let hasSummary = recording.files.contains { (file: URL) -> Bool in file.lastPathComponent == summaryName }
            guard !hasSummary else { continue }
            summaryAsked.insert(recording.id)
            _ = await summaries.summary(for: recording)
        }
    }

    /// Starts the copying itself, off the main thread, unless the folder was changed or
    /// forgotten while the summaries were being made.
    private func startPass(generation passGeneration: Int) {
        guard passGeneration == generation, let bookmark = defaults.data(forKey: Self.bookmarkKey) else {
            isCopying = false
            updateStatus()
            if wantsAnotherPass {
                wantsAnotherPass = false
                sync()
            }
            return
        }
        let pass = ExportFolderPass(
            bookmark: bookmark,
            sources: sources(),
            inProgress: inProgress.map(Self.path(of:)),
            disk: disk
        )
        let progress: @Sendable (Int) async -> Void = { [weak self] (left: Int) in
            await self?.heard(left: left, generation: passGeneration)
        }
        Task { [weak self] in
            let outcome = await Task.detached {
                await pass.run(progress: progress)
            }.value
            self?.finished(outcome, generation: passGeneration)
        }
    }

    // MARK: Choosing

    /// Takes the folder picked in the system's folder picker.
    func choose(_ result: Result<[URL], Error>) {
        guard !sample else { return }
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let bookmark = try disk.bookmark(forPicked: url)
                defaults.set(bookmark, forKey: Self.bookmarkKey)
                defaults.set(url.lastPathComponent, forKey: Self.nameKey)
                generation += 1
                folderName = url.lastPathComponent
                recordingCount = nil
                recordingsLeft = 0
                problem = nil
                updateStatus()
                sync()
            } catch {
                problem = "That folder can't be used. Choose another."
                updateStatus()
            }
        case .failure(let error):
            problem = "The folder could not be chosen: \(error.localizedDescription)"
            updateStatus()
        }
    }

    /// Stops copying and forgets the folder. Nothing in it is deleted.
    func forget() {
        guard !sample else { return }
        defaults.removeObject(forKey: Self.bookmarkKey)
        defaults.removeObject(forKey: Self.nameKey)
        generation += 1
        wantsAnotherPass = false
        folderName = nil
        recordingCount = nil
        recordingsLeft = 0
        problem = nil
        updateStatus()
    }

    // MARK: Passes

    private func heard(left: Int, generation passGeneration: Int) {
        guard passGeneration == generation else { return }
        recordingsLeft = left
        updateStatus()
    }

    private func finished(_ outcome: ExportFolderPass.Outcome, generation passGeneration: Int) {
        isCopying = false
        if passGeneration == generation {
            if let fresh = outcome.refreshedBookmark {
                defaults.set(fresh, forKey: Self.bookmarkKey)
            }
            if let count = outcome.recordings {
                recordingCount = count
                recordingsLeft = outcome.recordingsLeft
            }
            problem = outcome.problem
        }
        updateStatus()
        if wantsAnotherPass {
            wantsAnotherPass = false
            sync()
        }
    }

    /// Every file of every recording, with where it goes below the folder.
    private func sources() -> [ExportFolderPass.Source] {
        recordings.flatMap { (recording: Recording) -> [ExportFolderPass.Source] in
            recording.files.map { (file: URL) -> ExportFolderPass.Source in
                ExportFolderPass.Source(
                    url: file,
                    path: ExportPlan.relativePath(day: recording.day, fileName: file.lastPathComponent)
                )
            }
        }
    }

    /// A file's path below the folder: its day folder and its name.
    private static func path(of file: URL) -> String {
        ExportPlan.relativePath(day: file.deletingLastPathComponent().lastPathComponent, fileName: file.lastPathComponent)
    }

    private func updateStatus() {
        let line = ExportPlanStatus.line(
            folderChosen: folderName != nil,
            recordings: recordingCount,
            recordingsLeft: recordingsLeft,
            copying: isCopying,
            problem: problem
        )
        if line != status {
            status = line
        }
    }
}
