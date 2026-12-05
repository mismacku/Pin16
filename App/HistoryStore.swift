import Combine
import Foundation
import OBDCore

/// The last ten minutes of every live value, and each one's lowest and highest since the
/// owner reset them, for the graphs and hold values (see `ValueHistory`).
///
/// Values arrive up to about fourteen times a second. Every one is recorded, but like
/// `LogStore` this tells its screens about them only a few times a second, through
/// `revision`: publishing on every value would redraw every screen that watches it.
@MainActor
final class HistoryStore: ObservableObject {

    /// Goes up when there is something new to draw. Screens read the history after it
    /// changes.
    @Published private(set) var revision = 0

    private var history = ValueHistory()
    private var subscription: AnyCancellable?
    private var refreshScheduled = false

    private static let refreshNanoseconds: UInt64 = 250_000_000

    /// Records every pass of live data the model publishes, from now on.
    func attach(to model: AppModel) {
        subscription = model.$values
            .sink { [weak self] values in
                // The model publishes on the main actor, so this runs there.
                MainActor.assumeIsolated {
                    self?.record(values)
                }
            }
    }

    /// The value's samples from the last `seconds`, at most `points` of them, oldest
    /// first, in the field's own unit.
    func series(for field: String, seconds: TimeInterval, points: Int) -> [ValueHistory.Sample] {
        history.series(for: field, seconds: seconds, points: points, now: Date())
    }

    /// The value's newest sample, in the field's own unit.
    func latest(for field: String) -> ValueHistory.Sample? {
        history.latest(for: field)
    }

    /// The lowest the value has been since its last reset, in the field's own unit.
    func minimum(for field: String) -> Double? {
        history.minimum(for: field)
    }

    /// The highest the value has been since its last reset, in the field's own unit.
    func maximum(for field: String) -> Double? {
        history.maximum(for: field)
    }

    func resetExtremes(for field: String) {
        history.resetExtremes(for: field)
        revision += 1
    }

    func resetAllExtremes() {
        history.resetAllExtremes()
        revision += 1
    }

    private func record(_ values: [String: Double]) {
        guard !values.isEmpty else { return }
        history.record(values, at: Date())
        scheduleRefresh()
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.refreshNanoseconds)
            guard let self = self else { return }
            self.refreshScheduled = false
            self.revision += 1
        }
    }
}
