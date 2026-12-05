import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @EnvironmentObject private var recordings: RecordingStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: LaunchOptions.Tab
    /// The Dash tab's page: 0 is the Dash, 1 the first custom page.
    @State private var dashPage: Int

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
        case .codes, .log:
            return nil
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            DashPager(selection: $dashPage, startPage: options.page, startInEditing: options.edit)
                .tabItem { Label("Dash", systemImage: "speedometer") }
                .tag(LaunchOptions.Tab.dash)
            DataView()
                .tabItem { Label("Data", systemImage: "square.grid.2x2") }
                .tag(LaunchOptions.Tab.data)
            CodesView()
                .tabItem { Label("Codes", systemImage: "exclamationmark.triangle") }
                .tag(LaunchOptions.Tab.codes)
            LogView(store: model.logStore)
                .tabItem { Label("Log", systemImage: "text.alignleft") }
                .tag(LaunchOptions.Tab.log)
        }
        .onChange(of: watched, initial: true) { _, names in
            model.watch(names)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Behind another app or with the phone locked, a recording carries on.
            model.setInBackground(phase == .background)
            // Opened, or brought back to the front: go back to the adapter used last.
            if phase == .active && settings.autoConnect && !options.demo {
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
            // Launched with `-demo -record`: show a recording under way.
            if connected && options.demo && options.record {
                try? model.startRecording(
                    name: "demo-drive",
                    list: recordings.chosenSummary,
                    polls: recordings.chosenPolls,
                    in: recordings.directory(for: Date())
                )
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

    /// Asks iOS to turn the interface, as if the phone had been rotated. Only the
    /// `-landscape` launch argument uses it.
    private func turnInterface(to orientations: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
        }
    }
}
