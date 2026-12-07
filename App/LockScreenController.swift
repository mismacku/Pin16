import ActivityKit
import Combine
import Foundation
import OBDCore
import UIKit

/// Keeps the Lock Screen and the Dynamic Island showing a recording while one is under
/// way: the temperatures, the recording's clock, a Mark button, and an alarm.
///
/// It runs a Live Activity (`RecordingActivityAttributes`) for as long as the recording
/// does, which is when the app keeps running out of sight. What it shows is worked out by
/// `LockScreenStatus`, and `LockScreenPacer` decides when an update is worth sending.
///
/// The system's rules, which shape what is done here:
/// * A Live Activity can be started only while the app is in the foreground. A recording
///   started from the watch while the phone is locked gets its Live Activity the next
///   time the app comes to the front.
/// * It can be updated and ended from the background while the app is running.
/// * It stays active for at most eight hours; after that the system ends it, and the
///   recording goes on without it.
/// * The system may hold back updates it considers too frequent.
///
/// If Live Activities are turned off in iOS Settings, or the system refuses one, nothing
/// is shown and nothing is said: the recording itself is not affected.
@MainActor
final class LockScreenController: ObservableObject {

    private weak var model: AppModel?
    private var subscriptions: Set<AnyCancellable> = []
    private var becameActiveObserver: NSObjectProtocol?

    /// The Live Activity for the recording under way, once started.
    private var activity: Activity<RecordingActivityAttributes>?
    private var pacer = LockScreenPacer()
    /// The last update or end handed to the system. Each waits for the one before, so
    /// they reach the Lock Screen in order.
    private var sending: Task<Void, Never>?

    /// The latest of what is followed. `@Published` sends before the property changes, so
    /// each sink keeps the value it is given rather than reading the model.
    private var recording: AppModel.RecordingStatus?
    private var values: [String: Double] = [:]
    private var alarm: String?

    /// How far ahead each update's stale date is set. When no update arrives by then the
    /// Lock Screen dims the figures and says they are not updating.
    private static let staleSeconds: TimeInterval = 30

    init() {}

    /// Follows the model's recording and values, and the alarms, from here on.
    func attach(to model: AppModel, alarms: AlarmCenter) {
        guard self.model == nil else { return }
        self.model = model

        // A Live Activity left over from an earlier run of the app (it was stopped, or
        // crashed, during a recording) shows a recording that is no longer under way.
        for leftover in Activity<RecordingActivityAttributes>.activities {
            Task {
                await leftover.end(nil, dismissalPolicy: .immediate)
            }
        }

        // The Mark button on the Lock Screen marks the moment and does nothing else.
        LockScreenMarkRelay.mark = { [weak model] in
            _ = model?.mark(at: Date(), source: .phone)
        }

        model.$values
            .sink { [weak self] (values: [String: Double]) in
                self?.values = values
                self?.refresh()
            }
            .store(in: &subscriptions)
        alarms.$current
            .sink { [weak self] (alarm: AlarmCenter.Alarm?) in
                self?.alarm = alarm?.title
                self?.refresh()
            }
            .store(in: &subscriptions)
        model.$recording
            .sink { [weak self] (status: AppModel.RecordingStatus?) in
                self?.recordingChanged(status)
            }
            .store(in: &subscriptions)

        becameActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.startIfNeeded()
            }
        }
    }

    // MARK: Following the model

    private func recordingChanged(_ status: AppModel.RecordingStatus?) {
        recording = status
        guard let status = status else {
            end()
            return
        }
        if let activity = activity, !Self.isFor(activity, status) {
            // A new recording straight after another: start afresh.
            end()
        }
        if activity == nil {
            startIfNeeded()
        } else {
            refresh()
        }
    }

    /// Whether `activity` shows the recording `status` describes.
    private static func isFor(_ activity: Activity<RecordingActivityAttributes>, _ status: AppModel.RecordingStatus) -> Bool {
        activity.attributes.name == status.name && activity.attributes.started == status.started
    }

    private func currentStatus() -> LockScreenStatus {
        LockScreenStatus.make(
            values: values,
            fields: model?.fields ?? [],
            limits: GaugeLimits.byField,
            marks: recording?.marks ?? 0,
            alarm: alarm
        )
    }

    // MARK: The Live Activity

    /// Starts the Live Activity for the recording under way, if there is one without it
    /// and the app is in front. Called when a recording starts and each time the app
    /// comes to the front.
    private func startIfNeeded() {
        guard activity == nil, let recording = recording else { return }
        guard UIApplication.shared.applicationState == .active else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        pacer.reset()
        let now = Date()
        guard let first = pacer.offer(currentStatus(), at: now) else { return }
        let attributes = RecordingActivityAttributes(name: recording.name, started: recording.started)
        let content = ActivityContent(
            state: RecordingActivityAttributes.ContentState(status: first.status),
            staleDate: now.addingTimeInterval(Self.staleSeconds)
        )
        do {
            activity = try Activity<RecordingActivityAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            // Turned off, too many Live Activities, or the app is not quite in front.
            // The recording goes on; the next time the app comes to the front, this
            // is tried again.
            activity = nil
        }
    }

    /// Sends the status as it stands, if the pacer says it is worth sending.
    private func refresh() {
        guard let activity = activity, recording != nil else { return }
        let now = Date()
        guard let update = pacer.offer(currentStatus(), at: now) else { return }
        let content = ActivityContent(
            state: RecordingActivityAttributes.ContentState(status: update.status),
            staleDate: now.addingTimeInterval(Self.staleSeconds)
        )
        // A new alarm lights the screen and expands the Dynamic Island; on a watch the
        // title and body are shown as an alert.
        let alertConfiguration: AlertConfiguration? = update.alert
            ? update.status.alarm.map { (text: String) in
                AlertConfiguration(title: "Pin16", body: "\(text)", sound: .default)
            }
            : nil
        let previous = sending
        sending = Task {
            await previous?.value
            await activity.update(content, alertConfiguration: alertConfiguration)
        }
    }

    /// Ends the Live Activity and takes it off the Lock Screen at once: the recording is
    /// over, so its clock and figures mean nothing any more.
    private func end() {
        guard let activity = activity else { return }
        self.activity = nil
        pacer.reset()
        let previous = sending
        sending = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
