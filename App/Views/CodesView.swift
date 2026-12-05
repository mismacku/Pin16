import OBDCore
import SwiftUI

/// Fault codes and identification, with the way to the diagnostics screens (readiness,
/// freeze frame, monitor tests).
///
/// Everything here reads, except Clear codes: the one thing the app can change on the
/// truck. It says what will be lost and waits for the owner to agree, and that agreement
/// is the only thing that calls `AppModel.clearCodes()`.
struct CodesView: View {
    @EnvironmentObject private var model: AppModel
    /// The diagnostics screens' results. Owned here, so they outlast each screen.
    @StateObject private var diagnostics = DiagnosticsModel()
    @State private var path: [DiagnosticsScreen]
    @State private var isConfirmingClear: Bool

    /// `open` pushes one diagnostics screen at launch, and `confirmClear` opens the
    /// question Clear codes asks, both for screenshots. Neither clears anything.
    init(open: DiagnosticsScreen? = nil, confirmClear: Bool = false) {
        _path = State(initialValue: open.map { [$0] } ?? [])
        _isConfirmingClear = State(initialValue: confirmClear)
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
                    .disabled(!canUseTheTruck)

                    Button(role: .destructive) {
                        isConfirmingClear = true
                    } label: {
                        Label("Clear codes", systemImage: "trash")
                    }
                    .disabled(!canUseTheTruck)
                    // On the button, so the question appears beside what was tapped.
                    .confirmationDialog("Clear the fault codes?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                        Button("Clear codes", role: .destructive) {
                            Task {
                                await model.clearCodes()
                                // Readiness, the freeze frame and the test results all changed.
                                diagnostics.forget()
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(clearWarning)
                    }

                    if !model.codesMessage.isEmpty {
                        Text(model.codesMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                } footer: {
                    Text(footnote)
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
                    Text("Which emissions monitors have run, the values kept with a code, and the ECU's own test results.")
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

    /// Reading and clearing both need the truck (or the demo) on the other end, with
    /// nothing else of the kind under way. A recording played back has no codes in it.
    private var canUseTheTruck: Bool {
        model.isConnected && model.replaying == nil && !model.isReadingCodes && !model.isClearingCodes
    }

    private var footnote: String {
        if model.replaying != nil {
            return "Codes are not part of a recording. Close the playback and connect to the truck to read them."
        }
        return "Reading changes nothing. Clear codes is the one thing this app can change on the truck, and it asks first."
    }

    /// What the owner agrees to. A running engine is mentioned because the ECU may then
    /// refuse; the app does not stop the attempt.
    private var clearWarning: String {
        var text = "Stored and pending codes, the freeze frame and the monitors' test results are erased, and the check-engine light goes out. "
            + "Readiness starts over, so an emissions test can fail until the truck has checked itself again. "
            + "A fault that is still there sets its code again. Permanent codes stay. "
            + "Do it with the ignition on and the engine stopped."
        if (model.values["rpm"] ?? 0) > 300 {
            text += " The engine is running now, so the truck may refuse."
        }
        return text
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
