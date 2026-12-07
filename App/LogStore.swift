import Combine
import Foundation
import OBDCore

/// The log of commands and replies, kept apart from `AppModel`.
///
/// On the truck a line arrives about thirty times a second. While the log lived in the
/// model, each line made every screen redraw, which is what made scrolling stutter. Here
/// only the adapter traffic page in Settings watches it, and what it shows is refreshed a
/// few times a second rather than on every line, and not at all while paused.
@MainActor
final class LogStore: ObservableObject {

    /// What the adapter traffic page shows, oldest first.
    @Published private(set) var shown: [ELM327Session.LogEntry] = []

    /// While paused the list holds still so it can be read. Lines keep being recorded,
    /// and the list catches up when it resumes.
    @Published var isPaused = false {
        didSet {
            if !isPaused {
                shown = entries
            }
        }
    }

    private var entries: [ELM327Session.LogEntry] = []
    private var refreshScheduled = false

    private static let limit = 400
    private static let refreshNanoseconds: UInt64 = 250_000_000

    func append(_ entry: ELM327Session.LogEntry) {
        entries.append(entry)
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
        scheduleRefresh()
    }

    func clear() {
        entries.removeAll()
        shown = []
    }

    private func scheduleRefresh() {
        guard !isPaused, !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.refreshNanoseconds)
            guard let self = self else { return }
            self.refreshScheduled = false
            if !self.isPaused {
                self.shown = self.entries
            }
        }
    }
}
