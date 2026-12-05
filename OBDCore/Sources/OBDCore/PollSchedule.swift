import Foundation

/// Which blocks to read on each pass.
///
/// Through a Bluetooth adapter every request costs tens of milliseconds, most of it the
/// radio carrying the reply back a packet at a time, so reading all ten blocks takes
/// about 0.7 s on the truck. The values watched while driving come from three of them.
/// This reads those "fast" blocks on every pass and one of the others in turn, so the
/// driving values refresh several times a second and everything else every few seconds.
///
/// The first pass reads every block, so each value is on screen as soon as the link is
/// up. With no fast blocks named, every pass reads everything, as before.
public struct PollSchedule: Sendable {

    public let fast: [Poll]
    public let slow: [Poll]

    private var passes = 0
    private var turn = 0

    /// - Parameters:
    ///   - polls: every block to read, in the order to read them.
    ///   - fast: the ones to read on every pass.
    public init(polls: [Poll], fast: Set<Poll>) {
        self.fast = polls.filter { fast.contains($0) }
        self.slow = polls.filter { !fast.contains($0) }
    }

    /// The blocks for the next pass.
    public mutating func next() -> [Poll] {
        defer { passes += 1 }
        if passes == 0 || fast.isEmpty || slow.isEmpty {
            return fast + slow
        }
        let extra = slow[turn % slow.count]
        turn += 1
        return fast + [extra]
    }
}

extension Rules {

    /// The blocks that carry the named fields.
    public func polls(for names: Set<String>) -> Set<Poll> {
        Set(fields.filter { names.contains($0.name) }.compactMap { Poll(key: $0.poll) })
    }
}
