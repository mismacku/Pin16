import OBDCore
import SwiftUI

/// The Log tab: record a drive, and keep the recordings.
///
/// A recording is a capture in the format the owner's analysis tools read: a CSV with
/// one row per pass and a `.meta.json` beside it (see `CaptureWriter`). They are kept
/// on the phone by day until shared or deleted, and also show in the Files app.
struct LogView: View {
    @ObservedObject var store: LogStore

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore

    @State private var isStarting = false
    @State private var doomed: Recording?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    recordControl
                } footer: {
                    Text("Each recording is a CSV with one row per pass, with its .meta.json beside it. They are also in Files, under On My iPhone, Pin16.")
                }

                ForEach(recordings.days, id: \.self) { day in
                    Section {
                        ForEach(recordings.recordings(on: day)) { recording in
                            RecordingRow(recording: recording)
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
                    NavigationLink("Block lists") {
                        CaptureListsView()
                    }
                    NavigationLink("Adapter traffic") {
                        TrafficView(store: store)
                    }
                }
            }
            .navigationTitle("Log")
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
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recording.name)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 10) {
                        RecordingMark(started: recording.started)
                        Text("\(recording.rows) rows, \(recording.blocks) blocks")
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
                Button("Stop") {
                    model.stopRecording()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.red)
            }
        } else {
            Button {
                isStarting = true
            } label: {
                Label("Record", systemImage: "record.circle")
                    .font(.headline)
            }
            .disabled(!model.isConnected)

            if !model.isConnected {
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

/// One recording in the list: its name, when and how long, and a way to send it on.
private struct RecordingRow: View {
    let recording: Recording

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(recording.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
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

/// Names the recording, picks its block list, and starts it.
private struct StartRecordingSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var failure: String?

    /// The blocks to record: the chosen list's, or the app's own.
    private var polls: [Poll] {
        recordings.list(recordings.chosenList)?.polls ?? model.rules.polls
    }

    private var listName: String {
        recordings.list(recordings.chosenList)?.name ?? "App blocks"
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
                    Text("Left empty, it is named for the time, like drive-1340. Spaces become dashes.")
                }

                Section {
                    Picker("Blocks", selection: $recordings.chosenList) {
                        Text("App blocks (\(model.rules.polls.count))").tag(UUID?.none)
                        ForEach(recordings.lists) { list in
                            Text("\(list.name) (\(list.polls.count))").tag(UUID?.some(list.id))
                        }
                    }
                } footer: {
                    Text("Every block is read once per row. The adapter manages about 14 reads a second, so \(polls.count) blocks is about \(rowsPerSecond) rows a second. While recording, the screens update at that pace, and only from these blocks.")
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
                    .disabled(polls.isEmpty || !model.isConnected)
                }
            }
        }
    }

    private var rowsPerSecond: String {
        guard !polls.isEmpty else { return "0" }
        return (14.0 / Double(polls.count)).formatted(.number.precision(.fractionLength(1)))
    }

    private func start() {
        do {
            try model.startRecording(
                name: name,
                list: listName,
                polls: polls,
                in: recordings.directory(for: Date())
            )
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// The owner's block lists: which ids a recording reads.
private struct CaptureListsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore

    @State private var editing: CaptureList?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("App blocks")
                        .font(.body.weight(.medium))
                    Text(CaptureFormat.ids(model.rules.polls).replacingOccurrences(of: ",", with: ", "))
                        .font(.footnote.monospaced())
                        .foregroundStyle(Color.secondary)
                }
            } footer: {
                Text("The blocks the app decodes. Always there.")
            }

            Section {
                ForEach(recordings.lists) { list in
                    Button {
                        editing = list
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(list.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.primary)
                            Text(list.text)
                                .font(.footnote.monospaced())
                                .foregroundStyle(Color.secondary)
                                .lineLimit(3)
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) {
                            recordings.deleteList(list.id)
                        }
                    }
                }
                Button {
                    editing = CaptureList(name: "", polls: [])
                } label: {
                    Label("New list", systemImage: "plus.circle")
                }
            } header: {
                Text("Your lists")
            } footer: {
                Text("A list can hold any live-data id (01, 06 or 21), including ones the app cannot decode. They are recorded as raw bytes, to decode later.")
            }
        }
        .navigationTitle("Block lists")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { list in
            CaptureListEditor(list: list)
                .environmentObject(recordings)
        }
    }
}

/// Edits one list: a name, and ids typed or pasted in the logger's own form.
private struct CaptureListEditor: View {
    @EnvironmentObject private var recordings: RecordingStore
    @Environment(\.dismiss) private var dismiss

    private let id: UUID
    @State private var name: String
    @State private var text: String

    init(list: CaptureList) {
        id = list.id
        _name = State(initialValue: list.name)
        _text = State(initialValue: list.text)
    }

    private var parsed: (polls: [Poll], rejected: [String]) {
        CaptureIDs.parse(text)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Driveline", text: $name)
                }

                Section {
                    TextEditor(text: $text)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .frame(minHeight: 140)
                } header: {
                    Text("Ids")
                } footer: {
                    Text("As in a logcfg: 21:01,21:25,01:33. Commas, spaces or new lines between them. The order here is the order of the CSV's columns.")
                }

                Section {
                    Text("\(parsed.polls.count) blocks")
                    if !parsed.rejected.isEmpty {
                        Label(
                            "Not recordable: " + parsed.rejected.joined(separator: ", "),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(DashColor.danger)
                    }
                } footer: {
                    Text("Only read-only live-data ids are taken: services 01, 06 and 21.")
                }
            }
            .navigationTitle(trimmedName.isEmpty ? "New list" : trimmedName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        recordings.save(CaptureList(id: id, name: trimmedName, polls: parsed.polls))
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty || parsed.polls.isEmpty)
                }
            }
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
