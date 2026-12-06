import OBDCore
import SwiftUI

/// The Log tab: record a drive, keep the recordings, and open one to see it drawn or
/// play it back on the gauges.
///
/// A recording is a capture in the format the owner's analysis tools read: a CSV with
/// several rows a second and a `.meta.json` beside it (see `CaptureWriter`). They are kept
/// on the phone by day until shared or deleted, and also show in the Files app.
struct LogView: View {
    @ObservedObject var store: LogStore
    /// A recording to open without a tap. Only the `-playback` launch argument sets it.
    @Binding var opened: Recording?

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore

    @State private var isStarting = LaunchOptions().recordSheet
    @State private var doomed: Recording?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    recordControl
                } footer: {
                    Text("Recording carries on with the app behind another or the phone locked. Each one is a CSV with a row each time the engine's values are read, several a second, with its .meta.json beside it. They are also in Files, under On My iPhone, Pin16.")
                }

                ForEach(recordings.days, id: \.self) { day in
                    Section {
                        ForEach(recordings.recordings(on: day)) { recording in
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
                            ShareLink(items: recordings.recordings(on: day).flatMap(\.files)) {
                                Label("Share the day", systemImage: "square.and.arrow.up")
                                    .font(.footnote)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink("Adapter traffic") {
                        TrafficView(store: store)
                    }
                }
            }
            .navigationTitle("Log")
            .navigationDestination(item: $opened) { (recording: Recording) in
                PlaybackView(recording: recording)
            }
            .sheet(isPresented: $isStarting) {
                StartRecordingSheet()
                    .environmentObject(model)
                    .environmentObject(recordings)
            }
            .confirmationDialog(
                "Delete \(doomed?.name ?? "this recording")?",
                isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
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

    @ViewBuilder
    private var recordControl: some View {
        if let recording = model.recording {
            // The name and the clock on one line, the buttons on the next: side by side
            // there is not room for both without cutting the words short.
            VStack(alignment: .leading, spacing: 10) {
                Text(recording.name)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    RecordingMark(started: recording.started)
                    Text("\(recording.rows) rows, \(recording.blocks) blocks")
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
            if let problem = model.recordingProblem {
                // A mark that could not be saved says so here while the recording goes on.
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(DashColor.danger)
            }
        } else {
            Button {
                isStarting = true
            } label: {
                Label("Record", systemImage: "record.circle")
                    .font(.headline)
            }
            .disabled(!model.isConnected || model.replaying != nil)

            if model.replaying != nil {
                // A replay is not the truck: nothing from it may be kept as if it were.
                Text("A recording is playing back. Close it and connect to the truck to record.")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            } else if !model.isConnected {
                Text("Connect to the truck to record.")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            if let problem = model.recordingProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(DashColor.danger)
            }
        }
    }
}

/// One recording in the list: its name and marks, when and how long, and a way to send it
/// on.
private struct RecordingRow: View {
    let recording: Recording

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
                Text(summary)
                    .font(.footnote)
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
    }

    /// "13:40, 2:05, 184 rows, 10 blocks", or what is known of one that did not end.
    private var summary: String {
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

/// Every command the app sent and every reply it read, newest first.
private struct TrafficView: View {
    @ObservedObject var store: LogStore

    var body: some View {
        List(Array(store.shown.reversed())) { entry in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.direction == .tx ? "TX" : "RX")
                    .font(.caption2.monospaced())
                    .foregroundStyle(entry.direction == .tx ? Color.blue : Color.secondary)
                Text(entry.text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
        .listStyle(.plain)
        .overlay {
            if store.shown.isEmpty {
                ContentUnavailableView(
                    "Nothing yet",
                    systemImage: "text.alignleft",
                    description: Text("Commands and replies appear here once connected.")
                )
            }
        }
        .navigationTitle(store.isPaused ? "Traffic (paused)" : "Adapter traffic")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: transcript)
                    .disabled(store.shown.isEmpty)
                Button(store.isPaused ? "Resume" : "Pause") {
                    store.isPaused.toggle()
                }
                Button("Clear") {
                    store.clear()
                }
                .disabled(store.shown.isEmpty)
            }
        }
    }

    /// What is on screen as text, oldest first, for sharing. Each line starts with the
    /// time to the millisecond, which shows where a request's time goes.
    private var transcript: String {
        store.shown
            .map(\.line)
            .joined(separator: "\n")
    }
}
