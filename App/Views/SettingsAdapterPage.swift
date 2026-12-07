import OBDCore
import SwiftUI

/// The Adapter page of Settings: what the app is connected to and the voltage at the
/// port, Connect and Demo or Disconnect, whether to connect by itself when the app opens,
/// and the adapter's traffic. Disconnect does not ask first, as on the Dash.
struct SettingsAdapterPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings

    private var words: SettingsLinkWords {
        SettingsLinkWords(model: model)
    }

    var body: some View {
        Form {
            linkSection
            automaticSection
            trafficSection
        }
        .navigationTitle("Adapter")
    }

    private var linkSection: some View {
        Section {
            status
            facts
            buttons
        } footer: {
            if offersConnect {
                Text("Demo shows the screens with sample data built into the app, with no adapter and no truck.")
            }
        }
    }

    /// Connect and Demo are on offer: nothing is connected, and nothing is connecting.
    private var offersConnect: Bool {
        switch model.link {
        case .disconnected, .failed:
            return true
        case .connecting, .connected:
            return false
        }
    }

    private var automaticSection: some View {
        Section {
            Toggle("Connect automatically", isOn: $settings.autoConnect)
                .frame(minHeight: 44)
        } footer: {
            Text("Connects to the adapter used last as soon as the app opens.")
        }
    }

    private var trafficSection: some View {
        Section {
            NavigationLink(value: SettingsScreen.traffic) {
                Text("Adapter traffic")
            }
            .frame(minHeight: 44)
        } footer: {
            Text("Every command the app has sent the adapter, and every reply.")
        }
    }

    /// The state in a word or two, with more under it where there is more to say.
    private var status: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                statusMark
                Text(words.title)
                    .font(.headline)
            }
            if let detail = words.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    /// A spinner while connecting, otherwise a dot in the state's colour.
    @ViewBuilder
    private var statusMark: some View {
        if case .connecting = model.link {
            ProgressView()
        } else {
            Circle()
                .fill(words.color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
        }
    }

    /// The adapter's name, the voltage at the port and how often the gauges refresh,
    /// while connected to an adapter (the truck's or the demo's) and not a replay.
    @ViewBuilder
    private var facts: some View {
        if model.isConnected && model.replaying == nil {
            if !model.adapterName.isEmpty {
                LabeledContent("Name", value: model.adapterName)
                    .frame(minHeight: 44)
            }
            if let voltage = words.voltage {
                LabeledContent {
                    Text(voltage)
                        .monospacedDigit()
                } label: {
                    Text("At the port")
                }
                .frame(minHeight: 44)
            }
            if model.updatesPerSecond > 0 {
                LabeledContent {
                    Text(rate)
                        .monospacedDigit()
                } label: {
                    Text("Updates")
                }
                .frame(minHeight: 44)
            }
        }
    }

    private var rate: String {
        model.updatesPerSecond.formatted(.number.precision(.fractionLength(1))) + " a second"
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.link {
        case .disconnected, .failed:
            Button("Connect") {
                model.connect(demo: false)
            }
            .frame(minHeight: 44)
            Button("Demo") {
                model.connect(demo: true)
            }
            .frame(minHeight: 44)
        case .connecting:
            EmptyView()
        case .connected:
            Button("Disconnect", role: .destructive) {
                model.disconnect()
            }
            .frame(minHeight: 44)
        }
    }
}

/// How the link stands, in the words and colour the Settings tab shows it in: one line
/// on the tab's first screen, and the top of the Adapter page.
@MainActor
struct SettingsLinkWords {
    let model: AppModel

    /// "Connected", "Demo data", "Replay: drive-1340", "Not connected" and the like.
    var title: String {
        switch model.link {
        case .disconnected:
            return model.isWaitingForAdapter ? "Waiting for the adapter" : "Not connected"
        case .connecting:
            return "Connecting"
        case .connected(let demo):
            if let name = model.replaying {
                // A recording played back, which must never be taken for the truck.
                return "Replay: \(name)"
            }
            return demo ? "Demo data" : "Connected"
        case .failed:
            return "Connection failed"
        }
    }

    /// More about the state, where there is more to say.
    var detail: String? {
        switch model.link {
        case .disconnected:
            if model.isWaitingForAdapter {
                return "It connects by itself when the adapter used last is in range."
            }
            return "Plug the adapter in and turn the ignition on. Do not pair it in iOS Settings."
        case .connecting:
            return "Looking for the adapter."
        case .connected(let demo):
            if model.replaying != nil {
                return "A recording is playing back in place of the truck."
            }
            return demo ? "Sample data built into the app, with no adapter and no truck." : nil
        case .failed(let reason):
            return reason
        }
    }

    /// The voltage at the port, as "12.6 V", while connected to an adapter. The adapter
    /// reads it when it connects and when the codes are read.
    var voltage: String? {
        guard model.isConnected, model.replaying == nil, let volts = model.voltage else { return nil }
        return volts.formatted(.number.precision(.fractionLength(1))) + " V"
    }

    /// The state in one line: "Connected, 12.6 V at the port".
    var line: String {
        guard let voltage = voltage else { return title }
        return title + ", " + voltage + " at the port"
    }

    var color: Color {
        switch model.link {
        case .disconnected:
            return Color.gray
        case .connecting:
            return Color.orange
        case .connected:
            return model.replaying == nil ? Color.green : Color.orange
        case .failed:
            return Color.red
        }
    }
}
