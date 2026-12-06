import Foundation
import OBDCore
import WatchConnectivity
import WatchKit

/// The watch's end of the link to the phone app. It carries the four requests the watch
/// can make (status, start, stop, mark) and the statuses that come back, and keeps what
/// the watch knows in a `WatchRemote`, which decides what the screen shows.
///
/// WatchConnectivity calls the delegate methods on a queue of its own; each reads what
/// it needs there and hands it to the main actor.
@MainActor
final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {

    @Published private(set) var remote: WatchRemote
    /// A start or a stop is on its way and its reply has not come.
    @Published private(set) var busy = false

    /// True for a fixed state from the launch arguments: nothing is sent or received.
    private let fixed: Bool
    private var noticeTask: Task<Void, Never>?

    /// How long a refused command's reason stays on screen.
    private static let noticeSeconds: UInt64 = 3

    init(arguments: [String]) {
        if let state = WatchRemote.fixed(arguments: arguments, now: Date()) {
            remote = state
            fixed = true
        } else {
            remote = WatchRemote()
            fixed = false
        }
        super.init()
    }

    /// Starts the session. Its activation brings the last status the phone left, so the
    /// screen is right before the first reply.
    func start() {
        guard !fixed, WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    // MARK: Requests

    /// Asks the phone where things stand.
    func refresh() {
        send(.status)
    }

    func startRecording() {
        send(.startRecording)
    }

    func stopRecording() {
        send(.stopRecording)
    }

    /// Marks this moment: a click on the wrist and a count at once, then the phone is
    /// told the time of the tap. Out of reach, the mark is queued for the phone to take
    /// when it is back.
    func mark() {
        let command = WatchCommand.mark(at: Date())
        WKInterfaceDevice.current().play(.click)
        remote.tapMark()
        guard !fixed, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(command.message, replyHandler: { (reply: [String: Any]) -> Void in
                let status = WatchStatus(message: reply)
                Task { @MainActor in
                    self.markAnswered(status)
                }
            }, errorHandler: { (_: Error) -> Void in
                // Whether the phone got it is unknown: queue it, so the mark is not lost.
                Task { @MainActor in
                    self.queue(command)
                }
            })
        } else {
            queue(command)
        }
    }

    // MARK: Sending

    private func send(_ command: WatchCommand) {
        guard !fixed, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        let waits = command != .status
        if waits {
            busy = true
        }
        session.sendMessage(command.message, replyHandler: { (reply: [String: Any]) -> Void in
            let status = WatchStatus(message: reply)
            Task { @MainActor in
                self.answered(status, waited: waits)
            }
        }, errorHandler: { (_: Error) -> Void in
            Task { @MainActor in
                self.failed(waited: waits)
            }
        })
    }

    private func queue(_ command: WatchCommand) {
        _ = WCSession.default.transferUserInfo(command.message)
    }

    // MARK: Replies

    private func answered(_ status: WatchStatus?, waited: Bool) {
        if waited {
            busy = false
        }
        guard let status = status else { return }
        remote.answer(status)
        if status.problem != nil {
            refused()
        }
    }

    private func markAnswered(_ status: WatchStatus?) {
        guard let status = status else { return }
        remote.answerMark(status)
        if status.problem != nil {
            refused()
        }
    }

    private func failed(waited: Bool) {
        guard waited else { return }
        busy = false
        remote.show("The phone did not answer.")
        refused()
    }

    /// A buzz, and the notice taken down after a few seconds.
    private func refused() {
        WKInterfaceDevice.current().play(.failure)
        noticeTask?.cancel()
        noticeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.noticeSeconds * 1_000_000_000)
            if !Task.isCancelled {
                self.remote.clearNotice()
            }
        }
    }

    private func received(_ status: WatchStatus?) {
        guard let status = status else { return }
        remote.take(status)
    }

    private func reachabilityChanged(_ reachable: Bool) {
        let was = remote.reachable
        remote.reachable = reachable
        if reachable && !was {
            refresh()
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = WatchStatus(message: session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            self.received(context)
            self.remote.reachable = reachable
            self.refresh()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let status = WatchStatus(message: applicationContext)
        Task { @MainActor in
            self.received(status)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let status = WatchStatus(message: message)
        Task { @MainActor in
            self.received(status)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachabilityChanged(reachable)
        }
    }
}
