import OBDCore
import SwiftUI
import UIKit

/// Every value the app decodes: the link at the top, then the values by group (engine,
/// fuel, transmission, temperatures and so on), each with a line of its last minute. The
/// Dash tab shows the few watched while driving; this is the rest. A filter narrows the
/// list to one group, and tapping a value shows its graph. The values the link reads only
/// for a recording (misfire counts and the like) are listed while they have a value: while
/// a recording reads them, or one that has them plays back.
struct DataView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore

    /// The value whose graph is showing.
    @State private var charted: Field?
    @State private var openedAtLaunch = false
    /// The one group shown, or nil for all of them.
    @State private var filter: DataGroup?

    /// A value, by name, whose graph opens the first time the tab appears. For
    /// screenshots (see `LaunchOptions`).
    private let launchChart: String?

    init(launchChart: String? = nil) {
        self.launchChart = launchChart
    }

    private static let trendSeconds: TimeInterval = 60
    private static let trendPoints = 30

    var body: some View {
        // A recording-only value (misfire counts and the like) is listed only while it has
        // a value, so the group chosen in the filter can empty when a recording ends. The
        // choice is then let go (see `onChange` below), and until it is, every group shows.
        let groups = Presentation.grouped(Presentation.listed(model.fields, values: model.values))
        let present: [DataGroup] = groups.map { (entry: GroupedFields) -> DataGroup in entry.group }
        let active: DataGroup? = present.contains(where: { (group: DataGroup) -> Bool in group == filter }) ? filter : nil
        // The phone's GPS and motion run while their values are listed: all groups, or Phone.
        let phoneShown = active == nil || active == .phone
        let phoneSensors: Set<SensorHub.Sensor> = phoneShown
            ? SensorHub.sensors(for: model.fields.map { (field: Field) -> String in field.name })
            : []
        let now = Date()
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    LinkCard()

                    if let problem = model.rulesError {
                        Text("The decode rules did not load: \(problem)")
                            .font(.footnote)
                            .foregroundStyle(Color.red)
                    }

                    GroupFilter(groups: present, active: active, selection: $filter)

                    ForEach(groups.filter { active == nil || $0.group == active }) { (entry: GroupedFields) in
                        section(entry.group, entry.fields, now: now)
                    }

                    if model.isConnected && !model.blockErrors.isEmpty {
                        BlockErrorList(errors: model.blockErrors)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Look.background.ignoresSafeArea())
            .navigationTitle("Data")
            .usesPhoneSensors(phoneSensors)
            .onChange(of: present, initial: true) { (_: [DataGroup], shown: [DataGroup]) in
                // A group that has gone is not chosen again by itself when it comes back.
                if let chosen = filter, !shown.contains(chosen) {
                    filter = nil
                }
            }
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

    /// One group: its heading over a card of rows.
    private func section(_ group: DataGroup, _ fields: [Field], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .kerning(0.7)
                .foregroundStyle(Look.dim)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(fields) { field in
                    Button {
                        charted = field
                    } label: {
                        DataRow(field: field, value: model.values[field.name], trend: trend(of: field, now: now))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows a graph")

                    if field.id != fields.last?.id {
                        Divider()
                            .padding(.leading, 14)
                    }
                }
            }
            .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    /// The value's last minute, scaled to fill the little space it is drawn in.
    private func trend(of field: Field, now: Date) -> [ValueHistory.PlotPoint] {
        // Read `revision` so the lines are redrawn when the history has something new.
        _ = history.revision
        let samples = history.series(for: field.name, seconds: Self.trendSeconds, points: Self.trendPoints)
        return ValueHistory.plot(samples, seconds: Self.trendSeconds, now: now)
    }
}

/// The filter above the list: All, then one chip for each group there is.
private struct GroupFilter: View {
    let groups: [DataGroup]
    /// The group shown: the one chosen while it is among `groups`, else nil for all.
    let active: DataGroup?
    @Binding var selection: DataGroup?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(groups) { (group: DataGroup) in
                    chip(group.short, group)
                }
            }
        }
    }

    private func chip(_ title: String, _ group: DataGroup?) -> some View {
        let isOn = active == group
        return Button {
            selection = group
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? Look.accent : Color.primary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(isOn ? Look.accent.opacity(0.16) : Look.card, in: Capsule())
                // The chip is drawn 32 points tall and takes touches over 44.
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One value on the Data tab: its name, the line of its last minute, the number and unit.
/// The number takes its limit's colour once the reading is past one.
private struct DataRow: View {
    let field: Field
    let value: Double?
    let trend: [ValueHistory.PlotPoint]

    private var shown: (value: String, unit: String) {
        guard let value = value else { return ("\u{2014}", "") }
        return Presentation.text(for: field, value: value)
    }

    private var tint: Color? {
        guard let value = value else { return Color(uiColor: .tertiaryLabel) }
        return DashColor.text(for: GaugeLimits.level(for: field, value: value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(Presentation.title(for: field))
                .font(.subheadline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Sparkline(points: trend)
                .frame(width: 56, height: 20)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(shown.value)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint ?? Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(shown.unit)
                    .font(.caption)
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
            }
            .frame(width: 104, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .contentShape(Rectangle())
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
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
