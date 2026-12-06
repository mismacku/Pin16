import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @EnvironmentObject private var recordings: RecordingStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var drive: DriveComputer
    @EnvironmentObject private var playback: PlaybackController
    @EnvironmentObject private var trims: TrimMapStore
    @EnvironmentObject private var exportFolder: ExportFolderStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: LaunchOptions.Tab
    /// The Dash tab's page: 0 is the Dash, 1 the first custom page.
    @State private var dashPage: Int
    /// The recording the Log tab opens without a tap. Only `-playback` sets it.
    @State private var openedRecording: Recording?
    /// `-playback` has started its recording, so it is not started twice.
    @State private var didLaunchPlayback = false

    private let options: LaunchOptions

    init(options: LaunchOptions = LaunchOptions()) {
        self.options = options
        _tab = State(initialValue: options.tab)
        _dashPage = State(initialValue: options.page)
    }

    /// The values on the screen in front, which the link reads most often. Nil where the
    /// built-in Dash's own are wanted.
    private var watched: Set<String>? {
        switch tab {
        case .data:
            return Set(model.fields.map(\.name))
        case .dash:
            let index = dashPage - 1
            guard pages.layout.pages.indices.contains(index) else { return nil }
            return Set(pages.layout.pages[index].tiles.map(\.field))
        case .drive:
            // Fuel, power and the timers are worked out from the engine's values; the
            // model reads what they rest on.
            return ["mpg", "fuel_rate", "power", "torque", "power_wheel", "speed", "rpm"]
        case .codes, .log:
            return nil
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            DashPager(selection: $dashPage, startPage: options.page, startInEditing: options.edit)
                .withPlaybackBar()
                .tabItem { Label("Dash", systemImage: "speedometer") }
                .tag(LaunchOptions.Tab.dash)
            DataView(launchChart: options.chart)
                .withPlaybackBar()
                .tabItem { Label("Data", systemImage: "square.grid.2x2") }
                .tag(LaunchOptions.Tab.data)
            DriveView(open: options.screen, pullLaunch: options.pull, opensNewFillUp: options.newFillUp)
                .withPlaybackBar()
                .tabItem { Label("Drive", systemImage: "car") }
                .tag(LaunchOptions.Tab.drive)
            CodesView(open: options.diagnostics, confirmClear: options.clearSheet)
                .withPlaybackBar()
                .tabItem { Label("Codes", systemImage: "exclamationmark.triangle") }
                .tag(LaunchOptions.Tab.codes)
            LogView(store: model.logStore, opened: $openedRecording)
                .withPlaybackBar()
                .tabItem { Label("Log", systemImage: "text.alignleft") }
                .tag(LaunchOptions.Tab.log)
        }
        // The app's accent, for the selected tab and everything that can be tapped.
        .tint(Look.accent)
        // An alarm shows over whichever tab is in front.
        .overlay(alignment: .top) {
            AlarmBanner()
        }
        .onChange(of: watched, initial: true) { _, names in
            model.watch(names)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Behind another app or with the phone locked, a recording carries on.
            model.setInBackground(phase == .background)
            if phase == .background {
                // The Trip is otherwise saved every few seconds; do not lose the last ones.
                drive.save()
                trims.saveIfChanged()
            }
            if phase == .active {
                // Whatever the chosen folder still lacks is copied now: a recording
                // that ended with the folder out of reach, or with the app closing.
                exportFolder.sync()
            }
            // Opened, or brought back to the front: go back to the adapter used last.
            // Not over a recording being played back, and not in a demo launch.
            if phase == .active && settings.autoConnect && !options.demo && playback.recording == nil {
                model.connectAutomatically()
            }
        }
        .onChange(of: model.isConnected) { _, connected in
            // Keep the screen on while the phone is being used as a gauge.
            UIApplication.shared.isIdleTimerDisabled = connected

            // Launched with `-demo -tab codes`: fill the Codes screen without a tap.
            if connected && options.demo && options.tab == .codes {
                Task { await model.readCodes() }
            }
            // Launched with `-demo -playback`: record the demo briefly, then play it back.
            if connected && options.demo && options.playback && !didLaunchPlayback {
                didLaunchPlayback = true
                Task { await recordThenPlayBack() }
            }
            // Launched with `-demo -record`: show a recording under way.
            if connected && options.demo && options.record {
                try? model.startRecording(
                    name: "demo-drive",
                    list: recordings.chosenSummary,
                    polls: recordings.chosenPolls,
                    in: recordings.directory(for: Date())
                )
                if options.mark {
                    Task { await markTwice() }
                }
            }
        }
        .task {
            if options.demo {
                model.connect(demo: true)
            }
            if options.landscape {
                // The scene is not ready to turn on the very first frame.
                try? await Task.sleep(nanoseconds: 500_000_000)
                turnInterface(to: .landscapeRight)
            }
        }
    }

    /// For `-playback`: records a few seconds of the demo, then plays that recording
    /// back, and on the Log tab opens it. Screenshots only.
    private func recordThenPlayBack() async {
        do {
            try model.startRecording(
                name: "demo-drive",
                list: recordings.chosenSummary,
                polls: recordings.chosenPolls,
                in: recordings.directory(for: Date())
            )
        } catch {
            return
        }
        let file = model.recording?.csv.lastPathComponent
        if options.mark {
            await markTwice()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        } else {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        model.disconnect()
        recordings.refresh()
        guard let recording = recordings.recordings.first(where: { $0.csv.lastPathComponent == file }) else { return }
        try? playback.play(recording)
        if options.tab == .log {
            openedRecording = recording
        }
    }

    /// For `-mark`: two marks a little apart in the recording under way, one as from
    /// each place a mark can be made. Screenshots only.
    private func markTwice() async {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        model.mark(source: .phone)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        model.mark(source: .watch)
    }

    /// Asks iOS to turn the interface, as if the phone had been rotated. Only the
    /// `-landscape` launch argument uses it.
    private func turnInterface(to orientations: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
        }
    }
}

private extension View {
    /// The playback controls above the tab bar, on a tab's own screen. They take room
    /// only while a recording is being played back.
    func withPlaybackBar() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            PlaybackBar()
        }
    }
}
