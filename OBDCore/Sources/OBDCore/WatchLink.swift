import Foundation

// What the phone and the watch say to each other.
//
// The watch is a remote control for a recording: it can start one, stop it, and mark a
// moment in it. It never talks to the adapter or the truck; every request goes to the
// phone app, which does what its own buttons do. Both kinds of message travel as the
// dictionaries of plain values (text, numbers, dates) that WatchConnectivity carries,
// and both sides build and read them here, so they cannot drift apart.

/// What the watch asks of the phone. The phone answers each with a `WatchStatus`.
public enum WatchCommand: Equatable, Sendable {
    /// Nothing to do: say where things stand.
    case status
    /// Start a recording of what is ticked on the phone.
    case startRecording
    case stopRecording
    /// Mark the moment the wrist was tapped.
    case mark(at: Date)

    private static let key = "command"
    private static let timeKey = "at"

    /// The command as WatchConnectivity carries it.
    public var message: [String: Any] {
        switch self {
        case .status:
            return [Self.key: "status"]
        case .startRecording:
            return [Self.key: "start"]
        case .stopRecording:
            return [Self.key: "stop"]
        case .mark(let time):
            return [Self.key: "mark", Self.timeKey: time]
        }
    }

    /// Reads a command, or nil if the message is not one.
    public init?(message: [String: Any]) {
        switch message[Self.key] as? String {
        case "status":
            self = .status
        case "start":
            self = .startRecording
        case "stop":
            self = .stopRecording
        case "mark":
            guard let time = message[Self.timeKey] as? Date else { return nil }
            self = .mark(at: time)
        default:
            return nil
        }
    }
}

/// Where things stand on the phone, as the watch shows it.
public struct WatchStatus: Equatable, Sendable {

    /// What the phone app is connected to.
    public enum Link: String, Sendable {
        case notConnected
        /// The truck, through the adapter.
        case truck
        /// The built-in demo data.
        case demo
        /// A recording being played back, which cannot be recorded or marked.
        case replay
    }

    /// The recording under way.
    public struct Recording: Equatable, Sendable {
        public var name: String
        public var started: Date
        public var marks: Int

        public init(name: String, started: Date, marks: Int) {
            self.name = name
            self.started = started
            self.marks = marks
        }
    }

    public var link: Link
    /// Nil when nothing is being recorded.
    public var recording: Recording?
    /// Why the command this answers was not carried out, in words for the watch to show.
    /// Nil when it was, and in a status nobody asked for.
    public var problem: String?
    /// When the phone wrote this. A status that is older than the one in hand is ignored.
    public var sent: Date

    public init(link: Link, recording: Recording? = nil, problem: String? = nil, sent: Date = Date()) {
        self.link = link
        self.recording = recording
        self.problem = problem
        self.sent = sent
    }

    /// Whether a recording can be started: connected to the truck or the demo, with
    /// none under way.
    public var canStartRecording: Bool {
        (link == .truck || link == .demo) && recording == nil
    }

    private enum Key {
        static let link = "link"
        static let name = "recordingName"
        static let started = "recordingStarted"
        static let marks = "recordingMarks"
        static let problem = "problem"
        static let sent = "sent"
    }

    /// The status as WatchConnectivity carries it.
    public var message: [String: Any] {
        var out: [String: Any] = [Key.link: link.rawValue, Key.sent: sent]
        if let recording = recording {
            out[Key.name] = recording.name
            out[Key.started] = recording.started
            out[Key.marks] = recording.marks
        }
        if let problem = problem {
            out[Key.problem] = problem
        }
        return out
    }

    /// Reads a status, or nil if the message is not one.
    public init?(message: [String: Any]) {
        guard let text = message[Key.link] as? String, let link = Link(rawValue: text),
              let sent = message[Key.sent] as? Date else { return nil }
        self.link = link
        self.sent = sent
        self.problem = message[Key.problem] as? String
        if let name = message[Key.name] as? String, let started = message[Key.started] as? Date {
            self.recording = Recording(name: name, started: started, marks: message[Key.marks] as? Int ?? 0)
        } else {
            self.recording = nil
        }
    }
}
