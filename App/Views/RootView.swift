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
            LiveView()
                .tabItem { Label("Live", systemImage: "speedometer") }
                .tag(LaunchOptions.Tab.live)
            CodesView()
                .tabItem { Label("Codes", systemImage: "exclamationmark.triangle") }
                .tag(LaunchOptions.Tab.codes)
            LogView()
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
        }
    }
}
