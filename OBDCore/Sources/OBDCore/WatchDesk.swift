import Foundation

// How the phone answers the watch.
//
// The watch sends a `WatchCommand`; the phone looks at where things stand, decides what
// to do, does it the way its own buttons do, and answers with a `WatchStatus`. The
// deciding is here, apart from the app's model, so it can be tested: the app's
// `WatchBridge` describes the phone as a `WatchDesk.Phone`, asks for a `Plan`, and
// carries it out. Nothing here, and nothing a plan can say, reaches the adapter: the
// only things the watch can have done are starting, stopping and marking a recording.

/// The phone's side of the watch link, without the framework that carries it.
public enum WatchDesk {

    /// What the watch is told of the phone: what it is connected to and what is being
    /// recorded. The rows of a recording are left out on purpose, since they change many
    /// times a second: the watch is told again only when this changes.
    public struct Phone: Equatable, Sendable {
        public var link: WatchStatus.Link
        public var recording: WatchStatus.Recording?

        public init(link: WatchStatus.Link, recording: WatchStatus.Recording? = nil) {
            self.link = link
            self.recording = recording
        }

        /// The status that says where things stand, with why a command was not carried
        /// out if it was not.
        public func status(problem: String? = nil, sent: Date = Date()) -> WatchStatus {
            WatchStatus(link: link, recording: recording, problem: problem, sent: sent)
        }
    }

    /// What the phone does for a command, before it answers.
    public enum Plan: Equatable, Sendable {
        /// Nothing: say where things stand.
        case answer
        /// Nothing: say where things stand, and why the command was not carried out.
        case refuse(String)
        /// Start a recording of what is ticked on the phone's Log tab.
        case startRecording
        case stopRecording
        /// Mark this moment in the recording under way.
        case mark(at: Date)
    }

    // The words the watch shows when a command is not carried out. They are short,
    // because a watch face has room for little more.

    public static let notConnected = "Connect on the phone first."
    public static let playingBack = "The phone is playing a recording. Close it first."
    public static let nothingChosen = "Tick something to record on the phone first."
    public static let nothingRecorded = "Nothing is being recorded."
    public static let markNotSaved = "The mark could not be saved."

    /// What the watch is told the phone is connected to. A replay connects the way the
    /// demo does, so it is told apart by the name of the recording being played.
    public static func link(connected: Bool, demo: Bool, replaying: Bool) -> WatchStatus.Link {
        guard connected else { return .notConnected }
        if replaying { return .replay }
        return demo ? .demo : .truck
    }

    /// What to do for `command`. `blocksChosen` is how many blocks are ticked to record.
    ///
    /// Asking twice is harmless: a start while recording, and a stop with nothing being
    /// recorded, only say where things stand, since a tap on the watch can arrive after
    /// the same thing was done on the phone.
    public static func plan(for command: WatchCommand, phone: Phone, blocksChosen: Int) -> Plan {
        switch command {
        case .status:
            return .answer
        case .startRecording:
            if phone.recording != nil { return .answer }
            switch phone.link {
            case .notConnected:
                return .refuse(notConnected)
            case .replay:
                // Nothing played back may be written down as if it came from the truck.
                return .refuse(playingBack)
            case .truck, .demo:
                return blocksChosen > 0 ? .startRecording : .refuse(nothingChosen)
            }
        case .stopRecording:
            return phone.recording == nil ? .answer : .stopRecording
        case .mark(let time):
            return phone.recording == nil ? .refuse(nothingRecorded) : .mark(at: time)
        }
    }

    /// Why a mark was not made, once the phone has tried: the recording ended in the
    /// meantime, or the mark could not be written, for `reason` if the phone said why.
    public static func markProblem(stillRecording: Bool, reason: String?) -> String {
        guard stillRecording else { return nothingRecorded }
        return reason ?? markNotSaved
    }
}
