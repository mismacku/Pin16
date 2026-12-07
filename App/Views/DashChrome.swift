import OBDCore
import SwiftUI
import UIKit

// MARK: - Edit pages, from any page

/// Opens the Dash's Edit pages sheet. The pager puts one in the environment, so that the
/// ··· menu of whichever page is in front can open the sheet the pager owns.
struct DashPagesEditor {
    let open: () -> Void
}

private struct DashPagesEditorKey: EnvironmentKey {
    static var defaultValue: DashPagesEditor? { nil }
}

extension EnvironmentValues {
    /// The way to the Edit pages sheet; nil where a view is shown outside the Dash.
    var dashPagesEditor: DashPagesEditor? {
        get { self[DashPagesEditorKey.self] }
        set { self[DashPagesEditorKey.self] = newValue }
    }
}

// MARK: - A page

/// One page of the Dash, with what every page shares around its own content.
///
/// Upright: the link's state at the top (the `LinkCard` while not connected), with the
/// recording's clock and the ··· menu, and while recording a large Mark button pinned at
/// the bottom. Sideways, where there is no room to spare: a strip along the bottom with
/// the link's state, the menu and Mark.
///
/// `items` are the page's own actions, which go in the menu above Edit pages. The page
/// keeps any question they ask (a reset that cannot be undone) on itself.
struct DashPageFrame<Items: View, Upright: View, Sideways: View>: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let items: () -> Items
    private let upright: () -> Upright
    private let sideways: () -> Sideways

    init(
        @ViewBuilder items: @escaping () -> Items,
        @ViewBuilder upright: @escaping () -> Upright,
        @ViewBuilder sideways: @escaping () -> Sideways
    ) {
        self.items = items
        self.upright = upright
        self.sideways = sideways
    }

    private var isSideways: Bool { verticalSizeClass == .compact }

    var body: some View {
        Group {
            if isSideways {
                sidewaysLayout
            } else {
                uprightLayout
            }
        }
        .background(Look.background.ignoresSafeArea())
    }

    private var uprightLayout: some View {
        VStack(spacing: 8) {
            DashTopBar(items: items)
                .padding(.horizontal, 20)
                .padding(.top, 4)
            upright()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Pinned below the page, at the thumb's end of the screen: what is on the
            // page keeps its place and scrolls clear of it.
            if model.recording != nil {
                MarkButton(size: .dash)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Look.background)
            }
        }
    }

    private var sidewaysLayout: some View {
        VStack(spacing: 10) {
            sideways()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DashBottomStrip(items: items)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Upright and sideways

/// The top of an upright page. Connected: what the app is connected to, how fast the
/// values are refreshing, the recording's clock and the menu. Not connected: the
/// `LinkCard`, with Connect and Demo, and the menu in its corner.
private struct DashTopBar<Items: View>: View {
    @EnvironmentObject private var model: AppModel

    let items: () -> Items

    var body: some View {
        if model.isConnected {
            HStack(spacing: 8) {
                DashStatusLabel()
                if model.updatesPerSecond > 0 {
                    Text(rate + "/s")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Look.dim)
                        .lineLimit(1)
                        .accessibilityLabel(rate + " updates a second")
                }
                Spacer(minLength: 0)
                if let recording = model.recording {
                    RecordingPill(started: recording.started)
                }
                DashMoreMenu(items: items)
            }
            .frame(minHeight: 44)
        } else {
            LinkCard()
                .overlay(alignment: .topTrailing) {
                    DashMoreMenu(items: items)
                }
        }
    }

    private var rate: String {
        model.updatesPerSecond.formatted(.number.precision(.fractionLength(1)))
    }
}

/// The strip along the bottom of a sideways page: the link's state or Connect and Demo,
/// the recording's clock, the menu, and Mark under the right thumb, where it can be found
/// without looking.
private struct DashBottomStrip<Items: View>: View {
    @EnvironmentObject private var model: AppModel

    let items: () -> Items

    var body: some View {
        HStack(spacing: 14) {
            if model.isConnected {
                DashStatusLabel()
                if let recording = model.recording {
                    RecordingPill(started: recording.started)
                }
            } else {
                DashConnectButtons()
            }
            Spacer(minLength: 0)
            DashMoreMenu(items: items)
            if model.recording != nil {
                MarkButton(size: .row)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, model.recording != nil ? 4 : 0)
        .frame(height: 52)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - The menu

/// The Dash's ··· menu, the same on every page: Record or Stop recording, the page's own
/// actions, Edit pages, and Disconnect. They are kept here so that a stray touch while
/// driving does not find them; only Mark is on the page itself.
///
/// Record starts at once with what is ticked to record, as the watch's Record does; Stop
/// recording asks first, as on the watch. Neither shows while not connected or while a
/// recording is played back, which may never be recorded as if it came from the truck.
private struct DashMoreMenu<Items: View>: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recordings: RecordingStore
    @EnvironmentObject private var playback: PlaybackController
    @Environment(\.dashPagesEditor) private var pagesEditor

    let items: () -> Items

    @State private var isConfirmingStop = false
    /// Why the last Record did not start, until it has been read.
    @State private var problem: String?

    var body: some View {
        Menu {
            firstSection
            if let editor = pagesEditor {
                Section {
                    Button {
                        editor.open()
                    } label: {
                        Label("Edit pages", systemImage: "square.grid.2x2")
                    }
                }
            }
            if model.isConnected {
                Section {
                    Button(role: .destructive) {
                        model.disconnect()
                    } label: {
                        Label("Disconnect", systemImage: "xmark.circle")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // The same order whether the menu opens down from the top of the page or up
        // from the strip at its foot.
        .menuOrder(.fixed)
        .accessibilityLabel("More")
        .confirmationDialog("Stop recording?", isPresented: $isConfirmingStop, titleVisibility: .visible) {
            Button("Stop recording", role: .destructive) {
                stopRecording()
            }
            Button("Keep recording", role: .cancel) { }
        }
        .alert("Recording did not start", isPresented: isShowingProblem) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(problem ?? "")
        }
    }

    /// Recording and the page's own actions, under the adapter's name and the voltage at
    /// the port while connected.
    @ViewBuilder
    private var firstSection: some View {
        if model.isConnected {
            Section {
                recordButton
                items()
            } header: {
                Text(adapter.isEmpty ? "Link" : adapter)
            }
        } else {
            Section {
                items()
            }
        }
    }

    @ViewBuilder
    private var recordButton: some View {
        if model.recording != nil {
            Button(role: .destructive) {
                isConfirmingStop = true
            } label: {
                Label("Stop recording", systemImage: "stop.circle")
            }
        } else if canRecord {
            Button {
                startRecording()
            } label: {
                Label("Record", systemImage: "record.circle")
            }
        }
    }

    /// Connected to the truck or the demo, and not playing a recording back.
    private var canRecord: Bool {
        model.isConnected && playback.recording == nil && model.replaying == nil
    }

    private var adapter: String {
        var parts: [String] = []
        if !model.adapterName.isEmpty {
            parts.append(model.adapterName)
        }
        if let voltage = model.voltage {
            parts.append(voltage.formatted(.number.precision(.fractionLength(1))) + " V at the port")
        }
        return parts.joined(separator: ", ")
    }

    private var isShowingProblem: Binding<Bool> {
        Binding(
            get: { problem != nil },
            set: { (shown: Bool) in
                if !shown {
                    problem = nil
                }
            }
        )
    }

    /// Starts a recording of what is ticked, named for the time, exactly as a Record
    /// from the watch does.
    private func startRecording() {
        guard !recordings.chosenPolls.isEmpty else {
            problem = "Nothing is ticked to record. Tick what to record in the New recording sheet on the Recordings tab."
            return
        }
        do {
            try model.startRecording(
                name: "",
                list: recordings.chosenSummary,
                polls: recordings.chosenPolls,
                in: recordings.directory(for: Date())
            )
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Stops the recording and reads the folder again, as a Stop from the watch does.
    private func stopRecording() {
        model.stopRecording()
        recordings.refresh()
    }
}

// MARK: - Link state

/// The link in one line, while connected. Not connected, an upright page shows
/// `LinkCard` and a sideways one `DashConnectButtons`.
private struct DashStatusLabel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.replaying == nil ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if let name = model.replaying {
            // A recording played back, which must never be taken for the truck.
            return "Replay: \(name)"
        }
        if case .connected(let demo) = model.link {
            return demo ? "Demo data" : "Connected"
        }
        return "Not connected"
    }
}

/// The recording's clock on a red-tinted pill.
private struct RecordingPill: View {
    let started: Date

    var body: some View {
        RecordingMark(started: started, tint: Look.recordingText)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Look.recordingFill, in: Capsule())
    }
}

/// Connect and Demo for the sideways strip, where there is no room for `LinkCard`.
private struct DashConnectButtons: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            if case .connecting = model.link {
                ProgressView()
                Text("Connecting")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            } else {
                Button("Connect") {
                    model.connect(demo: false)
                }
                .buttonStyle(.borderedProminent)

                Button("Demo") {
                    model.connect(demo: true)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.small)
    }
}
