import OBDCore
import SwiftUI
import UIKit

/// Every value the app decodes: the link at the top, then one tile per field. The Dash
/// tab shows the few watched while driving; this is the rest. Tapping a tile shows that
/// value's graph.
struct DataView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore

    /// The value whose graph is showing.
    @State private var charted: Field?
    @State private var openedAtLaunch = false

    /// A value, by name, whose graph opens the first time the tab appears. For
    /// screenshots (see `LaunchOptions`).
    private let launchChart: String?

    init(launchChart: String? = nil) {
        self.launchChart = launchChart
    }

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LinkCard()

                    if let problem = model.rulesError {
                        Text("The decode rules did not load: \(problem)")
                            .font(.footnote)
                            .foregroundStyle(Color.red)
                    }

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Presentation.ordered(model.fields)) { field in
                            Button {
                                charted = field
                            } label: {
                                GaugeTile(field: field, value: model.values[field.name])
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows a graph")
                        }
                    }

                    if model.isConnected && !model.blockErrors.isEmpty {
                        BlockErrorList(errors: model.blockErrors)
                    }
                }
                .padding()
            }
            .navigationTitle("Data")
            .onAppear {
                guard !openedAtLaunch else { return }
                openedAtLaunch = true
                if let name = launchChart {
                    charted = model.fields.first { $0.name == name }
                }
            }
            .sheet(item: $charted) { field in
                GaugeChartView(field: field)
                    .environmentObject(history)
            }
        }
    }
}

/// The link's state, with the buttons that change it.
struct LinkCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
                Text(title)
                    .font(.headline)
                Spacer()
                if model.isConnected && model.updatesPerSecond > 0 {
                    Text(rate)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }

            if !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }

            buttons
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var title: String {
        switch model.link {
        case .disconnected:
            return "Not connected"
        case .connecting:
            return "Connecting"
        case .connected(let demo):
            if let name = model.replaying {
                return "Replay: \(name)"
            }
            return demo ? "Demo data" : "Connected"
        case .failed:
            return "Connection failed"
        }
    }

    private var detail: String {
        switch model.link {
        case .disconnected:
            if model.isWaitingForAdapter {
                return "Waiting for the adapter used last. It connects by itself when the adapter is in range."
            }
            return "Plug the adapter in and turn the ignition on. Do not pair it in iOS Settings."
        case .connecting:
            return "Looking for the adapter."
        case .connected:
            var parts: [String] = []
            if !model.adapterName.isEmpty {
                parts.append(model.adapterName)
            }
            if let voltage = model.voltage {
                parts.append(voltage.formatted(.number.precision(.fractionLength(1))) + " V at the port")
            }
            return parts.joined(separator: " · ")
        case .failed(let reason):
            return reason
        }
    }

    private var rate: String {
        model.updatesPerSecond.formatted(.number.precision(.fractionLength(1))) + " updates/s"
    }

    private var color: Color {
        switch model.link {
        case .disconnected:
            return Color.gray
        case .connecting:
            return Color.orange
        case .connected:
            return Color.green
        case .failed:
            return Color.red
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.link {
        case .disconnected, .failed:
            HStack(spacing: 12) {
                Button("Connect") {
                    model.connect(demo: false)
                }
                .buttonStyle(.borderedProminent)

                Button("Demo") {
                    model.connect(demo: true)
                }
                .buttonStyle(.bordered)
            }
        case .connecting:
            ProgressView()
        case .connected:
            Button("Disconnect") {
                model.disconnect()
            }
            .buttonStyle(.bordered)
        }
    }
}

/// One value: title, number, unit.
struct GaugeTile: View {
    let field: Field
    let value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Presentation.title(for: field))
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(shownValue)
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(shownUnit)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var shownValue: String {
        guard let value = value else { return "—" }
        return Presentation.text(for: field, value: value).value
    }

    private var shownUnit: String {
        guard let value = value else { return "" }
        return Presentation.text(for: field, value: value).unit
    }
}

/// The blocks that did not answer on the latest pass, and why.
struct BlockErrorList: View {
    let errors: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Blocks that did not answer")
                .font(.footnote.weight(.semibold))
            ForEach(errors.keys.sorted(), id: \.self) { key in
                Text("\(key): \(errors[key] ?? "")")
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
