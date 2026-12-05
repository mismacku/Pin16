import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tab: LaunchOptions.Tab

    private let options: LaunchOptions

    init(options: LaunchOptions = LaunchOptions()) {
        self.options = options
        _tab = State(initialValue: options.tab)
    }

    var body: some View {
        TabView(selection: $tab) {
            DashPager(startPage: options.page, startInEditing: options.edit)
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
        .onChange(of: model.isConnected) { _, connected in
            // Keep the screen on while the phone is being used as a gauge.
            UIApplication.shared.isIdleTimerDisabled = connected

            // Launched with `-demo -tab codes`: fill the Codes screen without a tap.
            if connected && options.demo && options.tab == .codes {
                Task { await model.readCodes() }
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
