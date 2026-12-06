import Foundation

// What the watch shows, worked out from what it knows: the last status the phone sent,
// whether the phone is in reach, and the marks tapped on the wrist that the phone has
// not counted yet. The watch app only draws the result and carries the messages, so
// every decision here can be tested without a watch.

/// The watch app's one screen, in the form it takes for what the watch knows.
public enum WatchScreen: Equatable, Sendable {
    /// A recording is under way: Mark fills the screen.
    /// - marks: the phone's count, plus the taps it has not counted yet.
    /// - waiting: taps the phone has not counted yet.
    /// - canStop: whether Stop can be offered. A stop cannot wait for the phone, so it
    ///   is offered only while the phone is in reach.
    case recording(started: Date, marks: Int, waiting: Int, canStop: Bool)
    /// Connected and not recording: a recording can be started.
    case ready
    /// Nothing can be done from the wrist: one line that says what to do.
    case message(String)
}

/// What the watch knows of the phone, and the rules for changing it.
public struct WatchRemote: Equatable, Sendable {

    /// The newest status the phone has sent, or nil before the first.
    public private(set) var status: WatchStatus?
    /// Whether the phone can be reached now.
    public var reachable: Bool
    /// Why the last command was refused, in the phone's words, until it is cleared.
    public private(set) var notice: String?
    /// The count of marks the watch expects the recording to hold, its own taps
    /// included. Nil when nothing was tapped in this recording.
    private var expectedMarks: Int?

    public init(status: WatchStatus? = nil, reachable: Bool = false) {
        self.status = status
        self.reachable = reachable
    }

    // MARK: Statuses

    /// Takes a status from the phone if it is newer than the one in hand, and returns
    /// whether it was taken. Statuses arrive by several paths and not always in order;
    /// the later `sent` is the truth.
    @discardableResult
    public mutating func take(_ incoming: WatchStatus) -> Bool {
        if let current = status, incoming.sent <= current.sent {
            return false
        }
        if !Self.sameRecording(status?.recording, incoming.recording) {
            expectedMarks = nil
        }
        status = incoming
        return true
    }

    /// Takes the phone's reply to a command: the status as usual, and its problem, if
    /// any, as the notice to show, even when the status itself is older than the one in
    /// hand.
    public mutating func answer(_ reply: WatchStatus) {
        take(reply)
        if let problem = reply.problem {
            notice = problem
        }
    }

    /// Takes the phone's reply to a mark. A refused mark is taken back from the count.
    public mutating func answerMark(_ reply: WatchStatus) {
        if reply.problem != nil, let expected = expectedMarks {
            expectedMarks = expected - 1
        }
        answer(reply)
    }

    /// Puts up a notice of the watch's own, such as a message that could not be sent.
    public mutating func show(_ text: String) {
        notice = text
    }

    public mutating func clearNotice() {
        notice = nil
    }

    // MARK: Marks

    /// Counts a tap on Mark at once, before the phone has heard of it. Does nothing
    /// when no recording is known, since Mark is not shown then.
    public mutating func tapMark() {
        guard let recording = status?.recording else { return }
        expectedMarks = max(expectedMarks ?? 0, recording.marks) + 1
    }

    /// The count of marks to show: the phone's, or more while taps are on their way.
    public var marks: Int {
        let counted = status?.recording?.marks ?? 0
        return max(counted, expectedMarks ?? 0)
    }

    /// Taps the phone has not counted yet.
    public var waiting: Int {
        marks - (status?.recording?.marks ?? 0)
    }

    // MARK: The screen

    public var screen: WatchScreen {
        guard let status = status else {
            return .message(reachable ? "Asking the phone…" : Self.outOfReach)
        }
        if let recording = status.recording {
            // Out of reach, the drive is probably still going: marks wait for the phone.
            return .recording(started: recording.started, marks: marks, waiting: waiting, canStop: reachable)
        }
        if !reachable {
            return .message(Self.outOfReach)
        }
        if status.canStartRecording {
            return .ready
        }
        switch status.link {
        case .replay:
            return .message("Pin16 is playing a recording. Stop it on the phone to record.")
        case .notConnected, .truck, .demo:
            return .message("Open Pin16 on the phone and connect.")
        }
    }

    private static let outOfReach = "The phone is out of reach. Open Pin16 on the phone."

    /// Whether two recordings are the same one, so taps counted in one still apply.
    private static func sameRecording(_ a: WatchStatus.Recording?, _ b: WatchStatus.Recording?) -> Bool {
        guard let a = a, let b = b else { return false }
        return a.name == b.name && a.started == b.started
    }

    // MARK: Fixed states

    /// The names `-state` takes on the command line.
    public static let fixedStateNames = ["idle", "recording", "unreachable", "notconnected"]

    /// A fixed, made-up state for screenshots without a phone, chosen by `-state <name>`
    /// among the launch arguments; nil when there is none or the name is unknown. The
    /// recording is "demo-drive", started a minute and 42 seconds before `now`, with 3
    /// marks.
    public static func fixed(arguments: [String], now: Date) -> WatchRemote? {
        guard let index = arguments.firstIndex(of: "-state"), index + 1 < arguments.count else { return nil }
        let recording = WatchStatus.Recording(name: "demo-drive", started: now.addingTimeInterval(-102), marks: 3)
        switch arguments[index + 1] {
        case "idle":
            return WatchRemote(status: WatchStatus(link: .truck, sent: now), reachable: true)
        case "recording":
            return WatchRemote(status: WatchStatus(link: .truck, recording: recording, sent: now), reachable: true)
        case "unreachable":
            return WatchRemote(status: WatchStatus(link: .truck, sent: now), reachable: false)
        case "notconnected":
            return WatchRemote(status: WatchStatus(link: .notConnected, sent: now), reachable: true)
        default:
            return nil
        }
    }
}
