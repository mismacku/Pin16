import Combine
import Foundation
import OBDCore
import WatchConnectivity

/// The phone's end of the link to the owner's Apple Watch, which is a remote control for
/// a recording: it can start one, stop it, and mark a moment in it.
///
/// The watch never talks to the adapter or the truck. Every request arrives here as a
/// `WatchCommand`; `WatchDesk` decides what it means given where things stand, and this
/// does what the phone's own buttons do: Record and Stop on the Recordings tab and the Dash, and Mark. Any
/// message that is not a `WatchCommand` is ignored.
///
/// The watch is also told where things stand without asking (a `WatchStatus` with no
/// problem) whenever the link, the recording or its marks change, but not for each row
/// recorded. It goes as the application context, which the watch gets the next time it
/// can, and as a message too while the watch app is open, so it shows at once.
@MainActor
final class WatchBridge: NSObject, ObservableObject, WCSessionDelegate {

    /// A watch is paired with the phone and has the app installed.
    @Published private(set) var isWatchAppInstalled = false
    /// The watch app is open and can be sent a message now.
    @Published private(set) var isWatchReachable = false

    private weak var model: AppModel?
    private weak var recordings: RecordingStore?
    private var session: WCSession?
    private var watching: AnyCancellable?
    /// What the watch was last told without asking, so it is told again only on a change.
    private var told: WatchDesk.Phone?
    /// The watch's marks written so far, to tell a second copy of one from a new one.
    private var marksTaken = WatchMarkLedger()

    /// Follows `model`, and opens the link to the watch if this phone can have one. Call
    /// it once, before any view exists: iOS may launch the app out of sight just to hand
    /// it a message from the watch, and the message must find the bridge ready.
    func attach(to model: AppModel, recordings: RecordingStore) {
        guard self.model == nil else { return }
        self.model = model
        self.recordings = recordings

        // Rows change many times a second; only a recording beginning or ending, or a
        // new mark, is news for the watch.
        let recordingChanges = model.$recording
            .map { (status: AppModel.RecordingStatus?) -> WatchStatus.Recording? in
                status.map { WatchStatus.Recording(name: $0.name, started: $0.started, marks: $0.marks) }
            }
            .removeDuplicates()
            .map { _ in () }
        watching = Publishers.Merge3(
            model.$link.map { _ in () },
            model.$replaying.map { _ in () },
            recordingChanges
        )
        .sink { [weak self] _ in
            // The publishers fire before the change lands: look once it has.
            Task { @MainActor in
                self?.tell(always: false)
            }
        }

        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        self.session = session
        session.activate()
    }

    // MARK: Commands

    /// Carries out `command` and says where things stand after it, with why it was not
    /// carried out if it was not.
    @discardableResult
    private func carryOut(_ command: WatchCommand) -> WatchStatus {
        guard let model = model, let recordings = recordings else {
            return WatchDesk.Phone(link: .notConnected).status(problem: WatchDesk.notConnected)
        }
        var problem: String?
        let plan = WatchDesk.plan(for: command, phone: phone(of: model), blocksChosen: recordings.chosenPolls.count)
        switch plan {
        case .answer:
            break
        case .refuse(let why):
            problem = why
        case .startRecording:
            // As the Recordings tab's Record sheet does with its name left empty.
            do {
                try model.startRecording(
                    name: "",
                    list: recordings.chosenSummary,
                    polls: recordings.chosenPolls,
                    in: recordings.directory(for: Date())
                )
            } catch {
                problem = error.localizedDescription
            }
        case .stopRecording:
            model.stopRecording()
            recordings.refresh()
        case .mark(let time):
            // The same tap can arrive twice, and one kept on the watch while the phone
            // was out of reach can arrive during a later recording. Neither is written,
            // and neither is a problem to show.
            guard let started = model.recording?.started,
                  marksTaken.shouldTake(at: time, recordingStarted: started) else { break }
            if model.mark(at: time, source: .watch) {
                marksTaken.took(at: time)
            } else {
                problem = WatchDesk.markProblem(stillRecording: model.recording != nil, reason: model.recordingProblem)
            }
        }
        return phone(of: model).status(problem: problem)
    }

    /// The phone as the watch sees it.
    private func phone(of model: AppModel) -> WatchDesk.Phone {
        let link: WatchStatus.Link
        switch model.link {
        case .connected(let demo):
            link = WatchDesk.link(connected: true, demo: demo, replaying: model.replaying != nil)
        case .disconnected, .connecting, .failed:
            link = .notConnected
        }
        let recording = model.recording.map {
            WatchStatus.Recording(name: $0.name, started: $0.started, marks: $0.marks)
        }
        return WatchDesk.Phone(link: link, recording: recording)
    }

    // MARK: Telling the watch

    /// Tells the watch where things stand: if that changed since it was last told, or
    /// `always`.
    private func tell(always: Bool) {
        guard let session = session, session.activationState == .activated, let model = model else { return }
        let now = phone(of: model)
        guard always || now != told else { return }
        told = now
        let message = now.status().message
        // This throws when no watch is paired or the watch app is not installed, and
        // then there is nobody to tell.
        try? session.updateApplicationContext(message)
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Sends the answer to a command that came without a way to reply, if the watch app
    /// is open to see it.
    private func answer(_ status: WatchStatus) {
        guard let session = session, session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(status.message, replyHandler: nil, errorHandler: nil)
    }

    private func watchChanged(installed: Bool, reachable: Bool) {
        if isWatchAppInstalled != installed {
            isWatchAppInstalled = installed
        }
        if isWatchReachable != reachable {
            isWatchReachable = reachable
        }
    }

    // MARK: WCSessionDelegate
    //
    // These are called on a queue of WatchConnectivity's. Each reads what it needs from
    // the session there, and goes on on the main actor, where the model lives.

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let installed = session.isPaired && session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            self.watchChanged(installed: installed, reachable: reachable)
            self.tell(always: true)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        // The owner is switching watches. Messages still in hand are delivered; there is
        // nothing to do until the session deactivates.
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Activate again, for the watch switched to.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let installed = session.isPaired && session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            self.watchChanged(installed: installed, reachable: reachable)
            self.tell(always: true)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let installed = session.isPaired && session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            self.watchChanged(installed: installed, reachable: reachable)
            if reachable {
                self.tell(always: true)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = WatchCommand(message: message) else { return }
        Task { @MainActor in
            self.answer(self.carryOut(command))
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let command = WatchCommand(message: message) else {
            // Not a command: nothing is done, but the sender is not left waiting.
            replyHandler([:])
            return
        }
        let reply = Reply(send: replyHandler)
        Task { @MainActor in
            reply.send(self.carryOut(command).message)
        }
    }

    /// Commands the watch queued while the phone was out of reach: marks, mostly. Their
    /// answers are not sent back, since the watch has moved on since; it learns what
    /// changed from the status sent when something does.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let command = WatchCommand(message: userInfo) else { return }
        Task { @MainActor in
            self.carryOut(command)
        }
    }
}

/// A reply handler, carried to the main actor to be called there. WatchConnectivity lets
/// it be called from any thread, and it is called exactly once.
private struct Reply: @unchecked Sendable {
    let send: ([String: Any]) -> Void
}
