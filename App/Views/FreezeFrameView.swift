import OBDCore
import SwiftUI

/// The freeze frame: the code that stored it and the values the ECU kept at that moment.
/// Pushed from the Codes tab.
struct FreezeFrameView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var diagnostics: DiagnosticsModel

    var body: some View {
        content
            .navigationTitle("Freeze frame")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        diagnostics.refreshFreezeFrame(model)
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(!model.isConnected || diagnostics.isReadingFreezeFrame)
                }
            }
            .onAppear {
                diagnostics.loadFreezeFrameIfNeeded(model)
            }
            .onChange(of: model.isConnected) { _, connected in
                if connected {
                    diagnostics.loadFreezeFrameIfNeeded(model)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let frame = diagnostics.freezeFrame {
            List {
                DiagnosticsStatusSection(
                    isReading: diagnostics.isReadingFreezeFrame,
                    error: diagnostics.freezeFrameError,
                    date: diagnostics.freezeFrameDate
                )
                if let code = frame.code {
                    frameSections(code: code, frame: frame)
                } else {
                    Section {
                        Label("No freeze frame stored", systemImage: "snowflake")
                    } footer: {
                        Text("The ECU keeps one when it stores a fault code.")
                    }
                }
            }
        } else {
            DiagnosticsPlaceholder(
                isReading: diagnostics.isReadingFreezeFrame,
                error: diagnostics.freezeFrameError,
                reading: "Reading the freeze frame"
            )
        }
    }

    @ViewBuilder
    private func frameSections(code: DTC, frame: FreezeFrame) -> some View {
        Section("Stored by") {
            Text(code.code)
                .font(.body.monospaced())
        }
        Section {
            ForEach(frame.readings) { reading in
                LabeledContent(reading.title, value: reading.displayText)
            }
        } header: {
            Text("Values when the code was stored")
        } footer: {
            if !footer(frame).isEmpty {
                Text(footer(frame))
            }
        }
    }

    /// The PIDs the frame holds that are not shown above, and why.
    private func footer(_ frame: FreezeFrame) -> String {
        var notes: [String] = []
        if !frame.undecoded.isEmpty {
            notes.append("Also stored, not decoded by this app: PID " + hexList(frame.undecoded) + ".")
        }
        if !frame.unanswered.isEmpty {
            notes.append("Listed but not answered: PID " + hexList(frame.unanswered) + ".")
        }
        return notes.joined(separator: " ")
    }

    private func hexList(_ pids: [UInt8]) -> String {
        pids.map { String(format: "%02X", $0) }.joined(separator: ", ")
    }
}
