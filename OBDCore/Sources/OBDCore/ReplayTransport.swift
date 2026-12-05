import Foundation

/// A place in a recording that moves on with the wall clock.
///
/// The rate is how many recorded seconds pass each real second: 0 holds still, 1 is
/// as driven, 2 and 4 are faster. The position never goes past the end; there it stops.
/// The transport reads it from the session's task while the screens move it from the
/// main thread, so every access holds a lock.
public final class ReplayClock: @unchecked Sendable {

    /// Seconds from the start of the recording to its last row.
    public let duration: TimeInterval

    private let lock = NSLock()
    private let now: @Sendable () -> TimeInterval
    /// The position at `anchorTime`, from which it moves on at `currentRate`.
    private var anchorPosition: TimeInterval = 0
    private var anchorTime: TimeInterval
    private var currentRate: Double

    /// `now` is a clock in seconds that only goes forward; the tests pass their own.
    public init(
        duration: TimeInterval,
        rate: Double = 1,
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.duration = max(duration, 0)
        self.now = now
        self.anchorTime = now()
        self.currentRate = max(rate, 0)
    }

    /// Seconds into the recording, from 0 to `duration`.
    public var position: TimeInterval {
        lock.withLock { positionLocked(at: now()) }
    }

    /// Recorded seconds a real second; 0 is paused. Negative is taken as 0.
    public var rate: Double {
        get { lock.withLock { currentRate } }
        set {
            lock.withLock {
                reanchor()
                currentRate = max(newValue, 0)
            }
        }
    }

    /// True once the position has reached the end.
    public var isAtEnd: Bool {
        position >= duration
    }

    /// Moves to `position` seconds in, held between the start and the end. The rate is kept.
    public func seek(to position: TimeInterval) {
        let target = position.isFinite ? min(max(position, 0), duration) : 0
        lock.withLock {
            anchorTime = now()
            anchorPosition = target
        }
    }

    /// Call with the lock held.
    private func positionLocked(at time: TimeInterval) -> TimeInterval {
        let moved = anchorPosition + max(time - anchorTime, 0) * currentRate
        return min(moved, duration)
    }

    /// Call with the lock held.
    private func reanchor() {
        let time = now()
        anchorPosition = positionLocked(at: time)
        anchorTime = time
    }
}

/// A transport that answers from a recording in place of the truck.
///
/// It is a `ScriptedTransport`, so nothing goes anywhere: `ELM327Session` writes to it
/// as to the adapter, through the same read-only checks, and every reply is made up from
/// what was recorded. Adapter set-up commands are answered as the demo adapter answers
/// them. A request for a block gets that block's reply from the row current at the
/// clock's position, framed as the adapter would print it; anything the recording does
/// not have, including fault codes and the VIN, gets `NO DATA`.
public enum ReplayTransport {

    public static func make(_ capture: CaptureReading, clock: ReplayClock) -> ScriptedTransport {
        ScriptedTransport(respond: { command in
            ReplayTransport.respond(to: command, capture: capture, at: clock.position)
        })
    }

    /// The adapter's output for one command line, without the prompt.
    public static func respond(to command: String, capture: CaptureReading, at position: TimeInterval) -> String {
        if command.hasPrefix("AT") {
            return DemoAdapter.respond(to: command)
        }
        guard let request = DemoAdapter.bytes(fromHex: command), request.count == 2 else {
            return "NO DATA"
        }
        let key = Poll(service: request[0], id: request[1]).key
        guard let reply = capture.row(at: position)?.replies[key] else {
            return "NO DATA"
        }
        return DemoAdapter.frames([request[0] &+ 0x40] + reply)
    }
}
