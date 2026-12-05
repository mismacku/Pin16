import OBDCore
import SwiftUI

/// Every command the app sent and every reply it read, newest first.
struct LogView: View {
    @ObservedObject var store: LogStore

    var body: some View {
        NavigationStack {
            List(Array(store.shown.reversed())) { entry in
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
                if store.shown.isEmpty {
                    ContentUnavailableView(
                        "Nothing yet",
                        systemImage: "text.alignleft",
                        description: Text("Commands and replies appear here once connected.")
                    )
                }
            }
            .navigationTitle(store.isPaused ? "Log (paused)" : "Log")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: transcript)
                        .disabled(store.shown.isEmpty)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(store.isPaused ? "Resume" : "Pause") {
                        store.isPaused.toggle()
                    }
                    Button("Clear") {
                        store.clear()
                    }
                    .disabled(store.shown.isEmpty)
                }
            }
        }
    }

    /// What is on screen as text, oldest first, for sharing. Each line starts with the
    /// time to the millisecond, which shows where a request's time goes.
    private var transcript: String {
        store.shown
            .map(\.line)
            .joined(separator: "\n")
    }
}
