import OBDCore
import SwiftUI

/// The on-board monitors' test results (service 06): each test's value against its
/// limits, with the misfire counts per cylinder. Pushed from the Codes tab.
///
/// A scan asks for every monitor the truck lists, one at a time behind the live reads,
/// so it takes a few seconds; the screen shows how far it has got.
struct MonitorsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var diagnostics: DiagnosticsModel

    var body: some View {
        content
            .navigationTitle("Monitor tests")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        diagnostics.refreshMonitors(model)
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(!model.isConnected || diagnostics.isScanningMonitors)
                }
            }
            .onAppear {
                diagnostics.loadMonitorsIfNeeded(model)
            }
            .onChange(of: model.isConnected) { _, connected in
                if connected {
                    diagnostics.loadMonitorsIfNeeded(model)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let scan = diagnostics.monitors {
            List {
                if let progress = diagnostics.monitorProgress {
                    Section {
                        ScanProgressRow(progress: progress)
                    }
                }
                DiagnosticsStatusSection(
                    isReading: false,
                    error: diagnostics.monitorsError,
                    date: diagnostics.monitorsDate
                )
                if scan.supported.isEmpty {
                    Section {
                        Text("The truck lists no monitor tests.")
                            .foregroundStyle(Color.secondary)
                    }
                } else {
                    summarySection(scan)
                    ForEach(scan.results) { result in
                        Section(result.name) {
                            ForEach(result.tests) { test in
                                TestRow(test: test)
                            }
                        }
                    }
                    failuresSection(scan)
                }
            }
        } else if model.isConnected, let progress = diagnostics.monitorProgress {
            ScanProgressRow(progress: progress)
                .padding()
        } else {
            DiagnosticsPlaceholder(
                isReading: diagnostics.isScanningMonitors,
                error: diagnostics.monitorsError,
                reading: "Reading the monitors"
            )
        }
    }

    private func summarySection(_ scan: MonitorScan) -> some View {
        let failed = scan.failedTestCount
        let text = failed == 0
            ? "\(scan.testCount) tests, all within their limits"
            : "\(failed) of \(scan.testCount) tests outside their limits"
        return Section {
            HStack(spacing: 10) {
                Image(systemName: failed == 0 ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(failed == 0 ? Color.green : Color.red)
                Text(text)
            }
            .accessibilityElement(children: .combine)
        } footer: {
            Text("A test passes when its value is between its minimum and maximum. A number marked raw uses a unit this app does not decode and is shown as the ECU sent it.")
        }
    }

    @ViewBuilder
    private func failuresSection(_ scan: MonitorScan) -> some View {
        let missing = scan.supported.filter { scan.failures[$0] != nil }
        if !missing.isEmpty {
            Section("Did not answer") {
                ForEach(missing, id: \.self) { monitor in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MonitorNames.monitor(monitor))
                        Text(scan.failures[monitor] ?? "")
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
    }
}

/// How far a scan has got: indefinite while the bitmaps are read, then a bar.
private struct ScanProgressRow: View {
    let progress: MonitorScanProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if progress.total == 0 {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding the truck's monitors")
                        .foregroundStyle(Color.secondary)
                }
            } else {
                ProgressView(value: Double(progress.done), total: Double(progress.total))
                Text("Read \(progress.done) of \(progress.total) monitors")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

/// One test: pass or fail as an icon, a colour and a word, its value and its limits.
private struct TestRow: View {
    let test: MonitorTest

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: test.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(test.passed ? Color.green : Color.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(test.title)
                Text(test.valueText)
                    .font(.body.monospacedDigit())
                Text("Limits " + test.minimumText + " to " + test.maximumText)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            Text(test.passed ? "Pass" : "Fail")
                .font(.caption.weight(.semibold))
                .foregroundStyle(test.passed ? Color.green : Color.red)
        }
        .accessibilityElement(children: .combine)
    }
}
