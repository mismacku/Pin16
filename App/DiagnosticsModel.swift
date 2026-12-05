import Combine
import Foundation
import OBDCore

/// The diagnostics screens pushed from the Codes tab.
enum DiagnosticsScreen: String, Hashable {
    case readiness
    case freezeFrame = "freezeframe"
    case monitors
}

/// Readiness, the freeze frame and the monitor test results: what was last read, whether
/// a read is under way, and what went wrong. Every read goes through
/// `AppModel.withSession`, alongside the live gauge reads, and only reads.
///
/// A read is not tied to the screen that started it: going back while the monitors are
/// scanned lets the scan finish, and the screen shows it on return.
@MainActor
final class DiagnosticsModel: ObservableObject {

    @Published private(set) var readiness: Readiness?
    @Published private(set) var readinessError: String?
    @Published private(set) var isReadingReadiness = false
    @Published private(set) var readinessDate: Date?

    @Published private(set) var freezeFrame: FreezeFrame?
    @Published private(set) var freezeFrameError: String?
    @Published private(set) var isReadingFreezeFrame = false
    @Published private(set) var freezeFrameDate: Date?

    @Published private(set) var monitors: MonitorScan?
    @Published private(set) var monitorsError: String?
    @Published private(set) var isScanningMonitors = false
    @Published private(set) var monitorsDate: Date?
    /// How far the scan under way has got; nil when none is.
    @Published private(set) var monitorProgress: MonitorScanProgress?

    // MARK: Reads

    /// Drops everything read so far, so that each screen reads again when next opened.
    /// For after the codes are cleared, which changes all three.
    func forget() {
        readiness = nil
        readinessError = nil
        readinessDate = nil
        freezeFrame = nil
        freezeFrameError = nil
        freezeFrameDate = nil
        monitors = nil
        monitorsError = nil
        monitorsDate = nil
        monitorProgress = nil
    }

    /// Reads readiness unless there is a reading to show already. For a screen appearing.
    func loadReadinessIfNeeded(_ app: AppModel) {
        if readiness == nil {
            refreshReadiness(app)
        }
    }

    func refreshReadiness(_ app: AppModel) {
        guard app.isConnected, !isReadingReadiness else { return }
        isReadingReadiness = true
        Task { @MainActor in
            do {
                let result = try await app.withSession { session in
                    try await session.readReadiness()
                }
                readiness = result
                readinessError = nil
                readinessDate = Date()
            } catch {
                readinessError = error.localizedDescription
            }
            isReadingReadiness = false
        }
    }

    /// Reads the freeze frame unless there is one to show already. For a screen appearing.
    func loadFreezeFrameIfNeeded(_ app: AppModel) {
        if freezeFrame == nil {
            refreshFreezeFrame(app)
        }
    }

    func refreshFreezeFrame(_ app: AppModel) {
        guard app.isConnected, !isReadingFreezeFrame else { return }
        isReadingFreezeFrame = true
        Task { @MainActor in
            do {
                let result = try await app.withSession { session in
                    try await session.readFreezeFrame()
                }
                freezeFrame = result
                freezeFrameError = nil
                freezeFrameDate = Date()
            } catch {
                freezeFrameError = error.localizedDescription
            }
            isReadingFreezeFrame = false
        }
    }

    /// Scans the monitors unless there is a scan to show already. For a screen appearing.
    func loadMonitorsIfNeeded(_ app: AppModel) {
        if monitors == nil {
            refreshMonitors(app)
        }
    }

    func refreshMonitors(_ app: AppModel) {
        guard app.isConnected, !isScanningMonitors else { return }
        isScanningMonitors = true
        monitorProgress = MonitorScanProgress(done: 0, total: 0)
        Task { @MainActor in
            do {
                let result = try await app.withSession { session in
                    try await session.readMonitors(progress: { [weak self] step in
                        Task { @MainActor in
                            self?.show(step)
                        }
                    })
                }
                monitors = result
                monitorsError = nil
                monitorsDate = Date()
            } catch {
                monitorsError = error.localizedDescription
            }
            isScanningMonitors = false
            monitorProgress = nil
        }
    }

    /// Shows a step of the scan. A step that arrives after the scan has ended is dropped.
    private func show(_ step: MonitorScanProgress) {
        guard isScanningMonitors else { return }
        monitorProgress = step
    }
}
