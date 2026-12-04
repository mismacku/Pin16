import OBDCore
import SwiftUI

/// Fault codes and identification. Read only: there is no clear button because the app
/// has no way to send one.
struct CodesView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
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
