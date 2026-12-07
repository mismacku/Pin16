import OBDCore
import SwiftUI

/// The screens the Recordings tab leads to from "From all recordings". `-screen` names
/// one to open at launch.
enum RecordingsScreen: String {
    case pulls
    case trims
    case fillups
}

/// The Recordings tab: record a drive, what all the recordings add up to (pulls, fuel
/// trims, fill-ups), and the recordings by day, each opening to its summary, playback,
/// charts and details.
///
/// A recording is a capture in the format the owner's analysis tools read: a CSV with
/// several rows a second and a `.meta.json` beside it (see `CaptureWriter`). They are kept
/// on the phone by day until shared or deleted, and also show in the Files app.
struct RecordingsView: View {
    /// A recording to open without a tap. Only the `-playback` launch argument sets it.
    @Binding var opened: Recording?

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore
    @EnvironmentObject private var fillUps: FillUpStore

    @State private var path: [RecordingsScreen]
    @State private var isStarting = LaunchOptions().recordSheet
    @State private var isAddingFillUp: Bool
    @State private var doomed: Recording?

    /// Passed on to the screen opened at launch. Only launch arguments set them.
    private let pullLaunch: String?
    private let fillUpsOpensNew: Bool

    /// `open` pushes one screen at launch, for screenshots. `opensNewFillUp` shows the
    /// sheet for a new fill-up: over the Fill-ups screen when that is the one opened, as
    /// its own + does, and otherwise over this list, as Add fill-up does.
    init(opened: Binding<Recording?>, open: RecordingsScreen? = nil, pullLaunch: String? = nil,
         opensNewFillUp: Bool = false) {
        _opened = opened
        _path = State(initialValue: open.map { (screen: RecordingsScreen) -> [RecordingsScreen] in [screen] } ?? [])
        _isAddingFillUp = State(initialValue: opensNewFillUp && open != .fillups)
        self.pullLaunch = pullLaunch
        fillUpsOpensNew = opensNewFillUp && open == .fillups
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                recordSection
                allRecordingsSection
                ForEach(recordings.days, id: \.self) { (day: String) in
                    daySection(day)
                }
            }
            .navigationTitle("Recordings")
            .navigationDestination(for: RecordingsScreen.self) { (screen: RecordingsScreen) in
                destination(screen)
            }
            .navigationDestination(item: $opened) { (recording: Recording) in
                PlaybackView(recording: recording, opensDetails: LaunchOptions().details)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isAddingFillUp = true
                    } label: {
                        Label("Add fill-up", systemImage: "drop")
                            .labelStyle(.titleAndIcon)
                            .frame(minHeight: 44)
                    }
                }
            }
            .sheet(isPresented: $isStarting) {
                StartRecordingSheet()
                    .environmentObject(model)
                    .environmentObject(recordings)
            }
            .sheet(isPresented: $isAddingFillUp) {
                FillUpEntrySheet()
                    .environmentObject(fillUps)
            }
            .confirmationDialog(
                "Delete \(doomed?.name ?? "this recording")?",
                isPresented: isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Delete recording", role: .destructive) {
                    if let recording = doomed {
                        recordings.delete(recording)
                    }
                    doomed = nil
                }
            } message: {
                Text("Its CSV and .meta.json are removed from the phone. This cannot be undone.")
            }
            .onChange(of: model.recording == nil) { _, _ in
                // A recording began or ended: read the folder again.
                recordings.refresh()
            }
            .onAppear {
                recordings.refresh()
            }
        }
    }

    // MARK: Sections

    private var recordSection: some View {
        Section {
            recordRows
        } footer: {
            Text("Recording carries on with the app behind another or the phone locked. Each one is a CSV with a row each time the engine's values are read, several a second, with its .meta.json beside it. They are also in Files, under On My iPhone, Pin16.")
        }
    }

    /// Record, or the recording under way in its place. Not connected, or while a
    /// recording plays back, Record is off and says why.
    @ViewBuilder
    private var recordRows: some View {
        if let status = model.recording {
            RecordingUnderWayRow(status: status)
        } else {
            Button {
                isStarting = true
            } label: {
                RecordRowLabel()
            }
            .disabled(!model.isConnected || model.replaying != nil)

            if let reason = cannotRecordReason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        if let problem = model.recordingProblem {
            // A mark that could not be saved, or what stopped the last recording, says so
            // here.
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(DashColor.danger)
        }
    }

    private var cannotRecordReason: String? {
        if model.replaying != nil {
            // A replay is not the truck: nothing from it may be kept as if it were.
            return "A recording is playing back. Close it and connect to the truck to record."
        }
        if !model.isConnected {
            return "Connect to the truck to record."
        }
        return nil
    }

    private var allRecordingsSection: some View {
        Section {
            link(.pulls, "Pulls", "flag.checkered")
            link(.trims, "Fuel trims", "square.grid.3x3")
            link(.fillups, "Fill-ups", "drop")
        } header: {
            Text("From all recordings")
        } footer: {
            Text("Full-throttle pulls found in your recordings, where the fuel trims sit across engine speed and load, and what the pump says against what the app worked out.")
        }
    }

    private func daySection(_ day: String) -> some View {
        let list = recordings.recordings(on: day)
        return Section {
            ForEach(list) { (recording: Recording) in
                NavigationLink {
                    PlaybackView(recording: recording)
                } label: {
                    RecordingRow(recording: recording)
                }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        doomed = recording
                    }
                }
            }
        } header: {
            HStack {
                Text(day)
                Spacer(minLength: 0)
                ShareLink(items: list.flatMap(\.files)) {
                    Label("Share the day", systemImage: "square.and.arrow.up")
                        .font(.footnote)
                }
            }
        }
    }

    // MARK: Navigation

    private func link(_ screen: RecordingsScreen, _ title: String, _ symbol: String) -> some View {
        NavigationLink(value: screen) {
            Label(title, systemImage: symbol)
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder
    private func destination(_ screen: RecordingsScreen) -> some View {
        switch screen {
        case .pulls:
            PullsView(launch: pullLaunch)
        case .trims:
            TrimMapView()
        case .fillups:
            FillUpsView(openNew: fillUpsOpensNew)
        }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding<Bool>(
            get: { doomed != nil },
            set: { (shown: Bool) in
                if !shown {
                    doomed = nil
                }
            }
        )
    }
}

/// Record, as a row: the red mark, and what the sheet it opens asks for. Greyed out with
/// the button it is in.
private struct RecordRowLabel: View {
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "record.circle")
                .font(.title)
                .foregroundStyle(isEnabled ? Color.red : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Record")
                    .font(.headline)
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                Text("Name it and choose what to read")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// The recording under way, in Record's place: its name and clock on one line, Mark and
/// Stop on the next.
private struct RecordingUnderWayRow: View {
    let status: AppModel.RecordingStatus

    @EnvironmentObject private var model: AppModel

    var body: some View {
        // The name and the clock on one line, the buttons on the next: side by side
        // there is not room for both without cutting the words short.
        VStack(alignment: .leading, spacing: 10) {
            Text(status.name)
                .font(.headline)
                .lineLimit(1)
            HStack(spacing: 10) {
                RecordingMark(started: status.started)
                Text("\(status.rows) rows, \(status.blocks) blocks")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            HStack(spacing: 12) {
                MarkButton(size: .row)
                Spacer(minLength: 0)
                Button("Stop") {
                    model.stopRecording()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.red)
            }
        }
    }
}

/// One recording in the list: its name and marks, and a line from the summary saved
/// beside it, or, without one, when and how long.
///
/// The summary is read from its file as the row appears, off the main thread. The row
/// never makes one: a recording that has none shows what its sidecar says until its page
/// has been opened.
private struct RecordingRow: View {
    let recording: Recording

    @EnvironmentObject private var summaries: SummaryStore

    /// The summary saved beside the recording, once read.
    @State private var saved: DriveSummary?

    /// `-samplesummary`: every recording's line comes from `DriveSummary.sample`, as its
    /// page does.
    private static let showsSample = LaunchOptions().sampleSummary

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(recording.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if recording.markCount > 0 {
                        MarkCountTag(count: recording.markCount)
                    }
                }
                Text(line)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            ShareLink(items: recording.files) {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Share \(recording.name)")
        }
        .frame(minHeight: 44, alignment: .leading)
        .task(id: savedKey) {
            await readSaved()
        }
    }

    private var line: String {
        if let summary = summary, let text = RecordingSummaryLine.text(for: summary) {
            return text
        }
        return plainLine
    }

    /// The summary the store already holds (made or read for the recording's page), else
    /// the one read from beside the recording.
    private var summary: DriveSummary? {
        if Self.showsSample {
            return DriveSummary.sample
        }
        return summaries.summaries[recording.id] ?? saved
    }

    /// True when a summary file is among the recording's files, as the list last read
    /// them. Nothing is read from a recording without one.
    private var hasSavedFile: Bool {
        let fileName = DriveSummary.url(beside: recording.csv).lastPathComponent
        return recording.files.contains { (file: URL) -> Bool in
            file.lastPathComponent == fileName
        }
    }

    /// Changes when a summary is saved beside the recording, so the row reads it then.
    private var savedKey: String {
        recording.id + (hasSavedFile ? "|summary" : "")
    }

    private func readSaved() async {
        guard hasSavedFile else {
            saved = nil
            return
        }
        guard !Self.showsSample, summaries.summaries[recording.id] == nil else { return }
        let csv = recording.csv
        let read = await Task.detached(priority: .utility) { () -> DriveSummary? in
            DriveSummary.saved(beside: csv)
        }.value
        saved = read
    }

    /// "13:40, 2:05, 184 rows, 10 blocks, 92 KB", or what is known of one that did not
    /// end.
    private var plainLine: String {
        guard let meta = recording.meta else {
            return "No .meta.json, " + size
        }
        var parts: [String] = []
        // started is "2026-12-05T13:40:02.512000-07:00".
        parts.append(String(meta.started.dropFirst(11).prefix(5)))
        if meta.finished == nil {
            parts.append("ended early")
        } else {
            if meta.run.rate > 0 {
                parts.append(RecordingMark.clock(Double(meta.samples) / meta.run.rate))
            }
            parts.append("\(meta.samples) rows")
        }
        parts.append("\(meta.polls.count) blocks")
        parts.append(size)
        if meta.error != nil {
            parts.append("stopped by an error")
        }
        return parts.joined(separator: ", ")
    }

    private var size: String {
        ByteCountFormatter.string(fromByteCount: Int64(recording.bytes), countStyle: .file)
    }
}

/// A recording's marks in its row: a flag and how many, counted when the list was read.
private struct MarkCountTag: View {
    let count: Int

    var body: some View {
        Label(String(count), systemImage: "flag.fill")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(DashColor.mark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MarkDisplay.count(count))
    }
}

/// Names the recording, ticks what goes in it, and starts it.
private struct StartRecordingSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var failure: String?

    private var reads: Int {
        recordings.chosenPolls.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("drive", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Name")
                } footer: {
                    Text("Left empty, it is named for the time, like drive-1340.")
                }

                Section {
                    ForEach(CaptureGroups.all) { group in
                        Toggle(isOn: isChosen(group)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.title)
                                Text(group.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                } header: {
                    Text("What to record")
                } footer: {
                    Text(pace)
                }

                if let failure = failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(DashColor.danger)
                    }
                }
            }
            .navigationTitle("New recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        start()
                    }
                    .disabled(reads == 0 || !model.isConnected || model.replaying != nil)
                }
            }
        }
    }

    private func isChosen(_ group: CaptureGroup) -> Binding<Bool> {
        Binding(
            get: { recordings.chosenGroups.contains(group.id) },
            set: { isOn in
                if isOn {
                    recordings.chosenGroups.insert(group.id)
                } else {
                    recordings.chosenGroups.remove(group.id)
                }
            }
        )
    }

    /// How fast rows will come. The adapter manages about 14 reads a second; on screen
    /// the gauges take every other one, out of sight the recording takes them all.
    private var pace: String {
        guard reads > 0 else { return "Tick at least one." }
        let hidden = 14.0 / Double(reads)
        let shown = hidden / 2
        func rate(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : 1)))
        }
        return "\(reads) reads a row. About \(rate(shown)) rows a second with the app on screen, where the gauges keep their own pace, and about \(rate(hidden)) with it out of sight."
    }

    private func start() {
        do {
            try model.startRecording(
                name: name,
                list: recordings.chosenSummary,
                polls: recordings.chosenPolls,
                in: recordings.directory(for: Date())
            )
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
