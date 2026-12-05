import OBDCore
import SwiftUI

/// Fault codes and identification, with the way to the diagnostics screens (readiness,
/// freeze frame, monitor tests). Read only: there is no clear button because the app has
/// no way to send one.
struct CodesView: View {
    @EnvironmentObject private var model: AppModel
    /// The diagnostics screens' results. Owned here, so they outlast each screen.
    @StateObject private var diagnostics = DiagnosticsModel()
    @State private var path: [DiagnosticsScreen]

    /// `open` pushes one diagnostics screen at launch, for screenshots.
    init(open: DiagnosticsScreen? = nil) {
        _path = State(initialValue: open.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button {
                        Task { await model.readCodes() }
                    } label: {
                        Label("Read codes", systemImage: "arrow.clockwise")
                    }
                    .disabled(!model.isConnected || model.isReadingCodes)

                    if !model.codesMessage.isEmpty {
                        Text(model.codesMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                } footer: {
                    Text("This app only reads. It cannot clear codes or change anything on the truck.")
                }

                Section {
                    NavigationLink(value: DiagnosticsScreen.readiness) {
                        Label("Readiness", systemImage: "checklist")
                    }
                    NavigationLink(value: DiagnosticsScreen.freezeFrame) {
                        Label("Freeze frame", systemImage: "snowflake")
                    }
                    NavigationLink(value: DiagnosticsScreen.monitors) {
                        Label("Monitor tests", systemImage: "waveform.path.ecg")
                    }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("Which emissions monitors have run, the values kept with a code, and the ECU's own test results. Read only, like everything here.")
                }

                codeSection("Stored", model.storedCodes)
                codeSection("Pending", model.pendingCodes)
                codeSection("Permanent", model.permanentCodes)

                Section("Vehicle") {
                    LabeledContent("VIN", value: model.vin.isEmpty ? "—" : model.vin)
                    LabeledContent("Calibration", value: calibrationText)
                    LabeledContent("Battery at the port", value: voltageText)
                }
            }
            .navigationTitle("Codes")
            .navigationDestination(for: DiagnosticsScreen.self) { screen in
                destination(screen)
            }
        }
    }

    @ViewBuilder
    private func destination(_ screen: DiagnosticsScreen) -> some View {
        switch screen {
        case .readiness:
            ReadinessView(diagnostics: diagnostics)
        case .freezeFrame:
            FreezeFrameView(diagnostics: diagnostics)
        case .monitors:
            MonitorsView(diagnostics: diagnostics)
        }
    }

    private var calibrationText: String {
        model.calibrationIDs.isEmpty ? "—" : model.calibrationIDs.joined(separator: ", ")
    }

    private var voltageText: String {
        guard let voltage = model.voltage else { return "—" }
        return voltage.formatted(.number.precision(.fractionLength(1))) + " V"
    }

    private func codeSection(_ title: String, _ codes: [DTC]) -> some View {
        Section(title) {
            if codes.isEmpty {
                Text("None")
                    .foregroundStyle(Color.secondary)
            } else {
                ForEach(codes) { code in
                    Text(code.code)
                        .font(.body.monospaced())
                }
            }
        }
    }
}
