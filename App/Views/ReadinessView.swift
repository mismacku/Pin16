import OBDCore
import SwiftUI

/// Readiness: the check-engine lamp, the stored-code count, which emissions monitors have
/// run since codes were cleared, and the counters kept since then. Pushed from the Codes
/// tab.
struct ReadinessView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var diagnostics: DiagnosticsModel

    var body: some View {
        content
            .navigationTitle("Readiness")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        diagnostics.refreshReadiness(model)
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(!model.isConnected || diagnostics.isReadingReadiness)
                }
            }
            .onAppear {
                diagnostics.loadReadinessIfNeeded(model)
            }
            .onChange(of: model.isConnected) { _, connected in
                if connected {
                    diagnostics.loadReadinessIfNeeded(model)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let readiness = diagnostics.readiness {
            List {
                DiagnosticsStatusSection(
                    isReading: diagnostics.isReadingReadiness,
                    error: diagnostics.readinessError,
                    date: diagnostics.readinessDate
                )
                lampSection(readiness)
                countersSection(readiness)
                monitorSections(readiness)
            }
        } else {
            DiagnosticsPlaceholder(
                isReading: diagnostics.isReadingReadiness,
                error: diagnostics.readinessError,
                reading: "Reading readiness"
            )
        }
    }

    private func lampSection(_ readiness: Readiness) -> some View {
        Section {
            LabeledContent("Check-engine lamp", value: readiness.status.lampOn ? "On" : "Off")
            LabeledContent("Stored codes", value: String(readiness.status.storedCodeCount))
            if let miles = readiness.milesWithLampOn {
                LabeledContent("Driven with the lamp on", value: milesText(miles))
            }
        }
    }

    @ViewBuilder
    private func countersSection(_ readiness: Readiness) -> some View {
        let rows = counterRows(readiness)
        if !rows.isEmpty {
            Section("Since codes were cleared") {
                ForEach(rows, id: \.title) { row in
                    LabeledContent(row.title, value: row.value)
                }
            }
        }
    }

    @ViewBuilder
    private func monitorSections(_ readiness: Readiness) -> some View {
        let status = readiness.status
        Section {
            ForEach(status.monitors.filter(\.supported)) { monitor in
                MonitorStateRow(title: monitor.title, complete: monitor.complete)
            }
        } header: {
            Text("Monitors")
        } footer: {
            Text(monitorsFooter(status))
        }

        if let thisDrive = readiness.thisDrive {
            let enabled = thisDrive.monitors.filter(\.supported)
            if !enabled.isEmpty {
                Section {
                    ForEach(enabled) { monitor in
                        MonitorStateRow(title: monitor.title, complete: monitor.complete)
                    }
                } header: {
                    Text("This drive")
                } footer: {
                    Text("The monitors enabled since the engine was started, and whether each has finished.")
                }
            }
        }

        let absent = status.monitors.filter { !$0.supported }
        if !absent.isEmpty {
            Section("Not on this truck") {
                ForEach(absent) { monitor in
                    Text(monitor.title)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
    }

    private func monitorsFooter(_ status: MonitorStatus) -> String {
        let meaning = "Complete: the monitor has run since codes were last cleared."
        if status.sparkIgnition {
            return meaning
        }
        return meaning + " This ECU reports a diesel; its once-per-drive monitors are not decoded here."
    }

    private struct CounterRow {
        let title: String
        let value: String
    }

    private func counterRows(_ readiness: Readiness) -> [CounterRow] {
        var rows: [CounterRow] = []
        if let miles = readiness.milesSinceCleared {
            rows.append(CounterRow(title: "Driven", value: milesText(miles)))
        }
        if let warmUps = readiness.warmUpsSinceCleared {
            rows.append(CounterRow(title: "Warm-ups", value: String(warmUps)))
        }
        if let minutes = readiness.minutesSinceCleared {
            rows.append(CounterRow(title: "Engine running", value: "\(minutes / 60) h \(minutes % 60) min"))
        }
        return rows
    }

    private func milesText(_ miles: Double) -> String {
        DiagnosticUnits.text(DisplayValue(value: miles, unit: "mi"), decimals: 0)
    }
}

/// One monitor's state, as an icon, a colour and a word, so it reads without colour.
private struct MonitorStateRow: View {
    let title: String
    let complete: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: complete ? "checkmark.circle.fill" : "clock.fill")
                .foregroundStyle(complete ? Color.green : Color.orange)
            Text(title)
            Spacer()
            Text(complete ? "Complete" : "Incomplete")
                .foregroundStyle(Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The top of a diagnostics list that has something to show: a read under way, the
/// last read's problem, or when it was read.
struct DiagnosticsStatusSection: View {
    @EnvironmentObject private var model: AppModel
    let isReading: Bool
    let error: String?
    let date: Date?

    var body: some View {
        Section {
            if isReading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading")
                        .foregroundStyle(Color.secondary)
                }
            } else if let error = error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.orange)
                    .font(.footnote)
            } else if let date = date {
                Text("Read at " + date.formatted(date: .omitted, time: .standard))
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            if !model.isConnected {
                Text("Not connected: this is the last reading.")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        } footer: {
            Text("Read only. Nothing on the truck is changed or cleared.")
        }
    }
}

/// What a diagnostics screen shows before it has anything: not connected, a read under
/// way, or why the read failed.
struct DiagnosticsPlaceholder: View {
    @EnvironmentObject private var model: AppModel
    let isReading: Bool
    let error: String?
    /// What the read under way is doing, such as "Reading readiness".
    let reading: String

    var body: some View {
        if !model.isConnected {
            ContentUnavailableView(
                "Not connected",
                systemImage: "antenna.radiowaves.left.and.right.slash",
                description: Text("Connect to the truck on the Data tab, then come back here.")
            )
        } else if let error = error, !isReading {
            ContentUnavailableView(
                "Could not read",
                systemImage: "exclamationmark.triangle",
                description: Text(error)
            )
        } else {
            ProgressView(reading)
        }
    }
}
