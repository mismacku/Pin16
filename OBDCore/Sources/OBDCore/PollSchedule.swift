import Foundation

/// Which block to read next.
///
/// Through the Bluetooth adapter a request takes about 70 ms on the truck whatever it
/// asks for, so there are about fourteen reads a second to share out. This shares them
/// by what is on screen:
///
/// * the engine block, the one that carries engine speed, takes every other read while
///   any of its values is on screen, so the tach moves about seven times a second;
/// * the other blocks with values on screen take turns in between;
/// * the blocks nobody is looking at get one read at the end of each round, so their
///   values are not stale when a screen that shows them opens.
///
/// The first call returns every block, so each value appears as soon as the link is up.
/// After that each call returns one.
public struct PollSchedule: Sendable {

    /// Every block, in reading order.
    public let polls: [Poll]
    /// The block that carries engine speed.
    public let engine: Poll?
    /// The blocks whose values are on screen. Set it whenever the screen changes.
    public var watched: Set<Poll> {
        didSet {
            if watched != oldValue {
                place = 0
            }
        }
    }

    private var started = false
    /// Reads since the start, for the engine block's turn.
    private var step = 0
    /// The place in the round of the other watched blocks.
    private var place = 0
    /// Whose turn it is among the unwatched blocks.
    private var restTurn = 0

    public init(polls: [Poll], engine: Poll? = nil, watched: Set<Poll> = []) {
        self.polls = polls
        self.engine = engine.flatMap { polls.contains($0) ? $0 : nil }
        self.watched = watched
    }

    /// The blocks to read next: all of them the first time, then one at a time.
    public mutating func next() -> [Poll] {
        if !started {
            started = true
            return polls
        }
        return one().map { [$0] } ?? []
    }

    private mutating func one() -> Poll? {
        guard !polls.isEmpty else { return nil }

        let leads = engine.map { watched.contains($0) } ?? false
        let others = polls.filter { watched.contains($0) && !(leads && $0 == engine) }
        let rest = polls.filter { !watched.contains($0) }

        guard leads, let engine = engine else {
            return side(others, rest)
        }
        defer { step += 1 }
        // With other blocks to show, the engine block takes every other read. With none,
        // it takes three in four and the unwatched blocks share the fourth.
        let enginesTurn = others.isEmpty ? step % 4 != 3 : step % 2 == 0
        if enginesTurn {
            return engine
        }
        return side(others, rest) ?? engine
    }

    /// The block to read for the screen's sake while a recording takes the other reads.
    ///
    /// A recording refreshes its own blocks once a row. So the screen's reads go to the
    /// engine block while it is on screen, which keeps the tach as lively as it is with
    /// no recording, and every fourth goes to a block on screen that the recording does
    /// not read. Nil when the screen needs nothing the recording is not already reading.
    public mutating func screenPick(logged: Set<Poll>) -> Poll? {
        let leads = engine.map { watched.contains($0) } ?? false
        let others = polls.filter { watched.contains($0) && !logged.contains($0) && $0 != engine }
        if leads, let engine = engine {
            defer { step += 1 }
            if others.isEmpty || step % 4 != 3 {
                return engine
            }
        } else if others.isEmpty {
            return nil
        }
        place += 1
        return others[(place - 1) % others.count]
    }

    /// The next block on screen that a recording does not read, or nil when it reads
    /// every block the screen shows. For a recording made at the engine block's pace,
    /// whose own reads keep the screen moving.
    public mutating func unloggedPick(logged: Set<Poll>) -> Poll? {
        let others = polls.filter { watched.contains($0) && !logged.contains($0) }
        guard !others.isEmpty else { return nil }
        place += 1
        return others[(place - 1) % others.count]
    }

    /// The next of the other watched blocks, with one unwatched block after each round.
    private mutating func side(_ others: [Poll], _ rest: [Poll]) -> Poll? {
        let round = others.count + (rest.isEmpty ? 0 : 1)
        guard round > 0 else { return nil }
        if place >= round {
            place = 0
        }
        let current = place
        place = (place + 1) % round
        if current < others.count {
            return others[current]
        }
        restTurn += 1
        return rest[(restTurn - 1) % rest.count]
    }
}

extension Rules {

    /// The blocks that carry the named fields.
    public func polls(for names: Set<String>) -> Set<Poll> {
        Set(fields.filter { names.contains($0.name) }.compactMap { Poll(key: $0.poll) })
    }
}

/// A running average of how often something happens, for the "updates/s" on screen.
public struct RateMeter: Sendable {

    public private(set) var perSecond: Double = 0
    private var last: Date?

    public init() {}

    /// Counts one more. The first only starts the clock.
    public mutating func mark(at now: Date = Date()) {
        defer { last = now }
        guard let last = last else { return }
        let interval = now.timeIntervalSince(last)
        guard interval > 0 else { return }
        let rate = 1 / interval
        perSecond = perSecond == 0 ? rate : perSecond * 0.8 + rate * 0.2
    }
}

extension ELM327Session.LogEntry {

    /// The entry as one line of a shared log: the time of day in UTC to the millisecond,
    /// the direction, the text. The milliseconds are what show where a request's time goes.
    public var line: String {
        Self.clock(date) + " " + direction.rawValue.uppercased() + " " + text
    }

    /// "17:14:13.482Z".
    static func clock(_ date: Date) -> String {
        let total = max(date.timeIntervalSince1970, 0)
        let whole = total.rounded(.down)
        let millis = min(Int(((total - whole) * 1000).rounded()), 999)
        let ofDay = Int(whole) % 86_400
        return String(format: "%02d:%02d:%02d.%03dZ", ofDay / 3600, (ofDay / 60) % 60, ofDay % 60, millis)
    }
}
