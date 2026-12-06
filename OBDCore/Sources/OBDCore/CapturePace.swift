import Foundation

/// A recording's rows gathered at the engine block's pace.
///
/// The adapter answers about fourteen requests a second, whatever they ask for. A row to
/// every whole pass spends them evenly, so each value is saved about once a second: too
/// seldom for a pull that is over in six. This spends them where a drive changes fastest.
/// In every twelve reads:
///
/// * the lead block, the one that carries engine speed, takes six, and each of its
///   replies writes a row: about seven rows a second;
/// * the quick blocks (fuel trims and ignition advance) take two;
/// * the steady blocks (commanded gear and lock-up) take one;
/// * the rest take the other three in turn.
///
/// A row holds the lead block's fresh reply and, in every other column, that block's
/// latest reply: read a moment ago and carried until it is read again. So every row is
/// complete, as a whole pass is, and anything that reads a capture reads this one. A
/// block that did not answer its latest read is `ERR` until it answers.
///
/// The first row is a whole pass, each block read once in column order, so that no
/// column starts empty.
public struct CapturePace: Sendable {

    /// The fields whose blocks are read more often than the rest, after the lead block.
    public static let quickFields: Set<String> = ["advance", "trim_b1", "trim_b2", "short_trim_b1", "short_trim_b2"]
    /// The fields whose blocks are read a little more often than the rest.
    public static let steadyFields: Set<String> = ["gear_commanded", "lockup"]

    private enum Slot: Sendable {
        case lead, quick, steady, rest
    }

    /// Twelve reads: six for the lead block, two quick, one steady, three for the rest.
    private static let cycle: [Slot] = [
        .lead, .quick, .lead, .rest, .lead, .steady,
        .lead, .quick, .lead, .rest, .lead, .rest,
    ]

    /// The capture's blocks, in column order.
    public let polls: [Poll]
    /// The block each of whose replies writes a row.
    public let lead: Poll

    private let quick: [Poll]
    private let steady: [Poll]
    private let rest: [Poll]

    /// Blocks read of the first whole pass.
    private var opening = 0
    /// The place in the cycle after that.
    private var step = 0
    private var quickTurn = 0
    private var steadyTurn = 0
    private var restTurn = 0
    private var latest: [String: [UInt8]] = [:]
    private var began: Date?

    /// Nil unless `lead` is one of `polls`.
    public init?(polls: [Poll], lead: Poll, quick: Set<Poll> = [], steady: Set<Poll> = []) {
        guard polls.contains(lead) else { return nil }
        self.polls = polls
        self.lead = lead
        self.quick = polls.filter { $0 != lead && quick.contains($0) }
        self.steady = polls.filter { $0 != lead && !quick.contains($0) && steady.contains($0) }
        self.rest = polls.filter { $0 != lead && !quick.contains($0) && !steady.contains($0) }
    }

    /// The block to read next.
    public var wanted: Poll {
        if opening < polls.count {
            return polls[opening]
        }
        return pick(Self.cycle[step]).poll
    }

    /// Takes the reply to `wanted`, or nil if it did not answer. `asked` is when the
    /// request went out. Returns a row when one is due: at the end of the first whole
    /// pass, timed from its first block, and after that at each read of the lead block,
    /// timed from that read.
    public mutating func take(_ reply: [UInt8]?, asked: Date, captureStarted: Date) -> CaptureRow? {
        if opening < polls.count {
            if opening == 0 {
                began = asked
                latest = [:]
            }
            latest[polls[opening].key] = reply
            opening += 1
            guard opening == polls.count else { return nil }
            let time = began ?? asked
            return CaptureRow(time: time, elapsed: time.timeIntervalSince(captureStarted), replies: latest)
        }

        let (slot, poll) = pick(Self.cycle[step])
        latest[poll.key] = reply
        switch slot {
        case .lead: break
        case .quick: quickTurn += 1
        case .steady: steadyTurn += 1
        case .rest: restTurn += 1
        }
        step = (step + 1) % Self.cycle.count

        guard poll == lead else { return nil }
        return CaptureRow(time: asked, elapsed: asked.timeIntervalSince(captureStarted), replies: latest)
    }

    /// The block a slot goes to, and the kind whose turn that uses up. A kind with no
    /// blocks gives its reads to another, and with no other blocks at all every read is
    /// the lead block's.
    private func pick(_ slot: Slot) -> (slot: Slot, poll: Poll) {
        let order: [Slot]
        switch slot {
        case .lead: return (.lead, lead)
        case .quick: order = [.quick, .rest, .steady]
        case .steady: order = [.steady, .rest, .quick]
        case .rest: order = [.rest, .quick, .steady]
        }
        for kind in order {
            switch kind {
            case .quick where !quick.isEmpty:
                return (.quick, quick[quickTurn % quick.count])
            case .steady where !steady.isEmpty:
                return (.steady, steady[steadyTurn % steady.count])
            case .rest where !rest.isEmpty:
                return (.rest, rest[restTurn % rest.count])
            default:
                continue
            }
        }
        return (.lead, lead)
    }
}

/// How a recording's rows are gathered: a whole pass to a row (`CapturePass`), or at the
/// engine block's pace (`CapturePace`).
public enum CaptureGather: Sendable {
    case whole(CapturePass)
    case paced(CapturePace)

    /// At the pace of `lead` when there is one and the capture reads it; a whole pass to
    /// a row otherwise. `rules` says which blocks carry the quick and the steady fields.
    public init(polls: [Poll], lead: Poll?, rules: Rules) {
        if let lead = lead,
           let pace = CapturePace(
               polls: polls,
               lead: lead,
               quick: rules.polls(for: CapturePace.quickFields),
               steady: rules.polls(for: CapturePace.steadyFields)
           ) {
            self = .paced(pace)
        } else {
            self = .whole(CapturePass(polls: polls))
        }
    }

    /// The lead block a paced capture would have: the one that carries engine speed, if
    /// the capture reads it.
    public static func lead(for polls: [Poll], rules: Rules) -> Poll? {
        rules.polls.first { rules.polls(for: ["rpm"]).contains($0) && polls.contains($0) }
    }

    public var isPaced: Bool {
        if case .paced = self { return true }
        return false
    }

    /// The block to read next.
    public var wanted: Poll {
        switch self {
        case .whole(let pass): return pass.wanted
        case .paced(let pace): return pace.wanted
        }
    }

    /// Takes the reply to `wanted` and returns a row when one is due.
    public mutating func take(_ reply: [UInt8]?, asked: Date, captureStarted: Date) -> CaptureRow? {
        switch self {
        case .whole(var pass):
            let row = pass.take(reply, asked: asked, captureStarted: captureStarted)
            self = .whole(pass)
            return row
        case .paced(var pace):
            let row = pace.take(reply, asked: asked, captureStarted: captureStarted)
            self = .paced(pace)
            return row
        }
    }
}
