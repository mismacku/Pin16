import OBDCore
import SwiftUI

/// Every command the app sent and every reply it read, newest first.
struct LogView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List(Array(model.log.reversed())) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.direction == .tx ? "TX" : "RX")
                        .font(.caption2.monospaced())
                        .foregroundStyle(entry.direction == .tx ? Color.blue : Color.secondary)
                    Text(entry.text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            .listStyle(.plain)
            .overlay {
                if model.log.isEmpty {
                    ContentUnavailableView(
                        "Nothing yet",
                        systemImage: "text.alignleft",
                        description: Text("Commands and replies appear here once connected.")
                    )
                }
            }
            .navigationTitle("Log")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: transcript)
                        .disabled(model.log.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") {
                        model.clearLog()
                    }
                    .disabled(model.log.isEmpty)
                }
            }
        }
    }

    /// The log as text, oldest first, for sharing.
    private var transcript: String {
        model.log
            .map { "\($0.date.ISO8601Format()) \($0.direction.rawValue.uppercased()) \($0.text)" }
            .joined(separator: "\n")
    }
}
