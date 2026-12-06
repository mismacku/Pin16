import Foundation

/// Where half a minute of a recording went: how many reads were made, how long the
/// adapter took to answer them, and how long the app held back on purpose. What is left
/// of the half minute is the app's own time between reads.
///
/// It is kept so that a stretch where the rows come slowly can be put down to the right
/// thing: an adapter slow to answer (the link, or other Bluetooth traffic on the phone),
/// or an app slow to ask (its own work on screen).
public struct CaptureTiming: Codable, Equatable, Sendable {
    /// Seconds into the recording at which the stretch began.
    public var from: Double
    /// Seconds of the recording it covers: the half minute, or less for the last one.
    public var seconds: Double
    /// Reads made in it.
    public var reads: Int
    /// Reads that took longer than `CaptureTimingLog.slowRead` to be answered.
    public var slow: Int
    /// Seconds spent waiting for the adapter to answer.
    public var adapter: Double
    /// Seconds the app waited on purpose, so as not to ask faster than the adapter likes.
    public var paused: Double
    /// Reads made with the app in front, not behind another or the phone locked.
    public var front: Int

    /// Seconds of the stretch that were neither the adapter's nor a pause: the app's own
    /// time between one reply and the next request.
    public var app: Double {
        max(seconds - adapter - paused, 0)
    }
}

/// Gathers `CaptureTiming` for a recording as its reads are made.
public struct CaptureTimingLog: Sendable {

    /// The length of one stretch, seconds.
    public static let stretch = 30.0
    /// A read answered in more than this many seconds counts as slow: about twice the
    /// usual time.
    public static let slowRead = 0.15

    public private(set) var stretches: [CaptureTiming] = []

    public init() {}

    /// Notes one read: when it was asked, in seconds into the recording, how long the
    /// adapter took, how long the app then paused on purpose, and whether the app was in
    /// front. `until` is when the app was ready to ask again.
    public mutating func note(asked: Double, until: Double, adapter: Double, paused: Double, inFront: Bool) {
        guard asked.isFinite, asked >= 0 else { return }
        let from = (asked / Self.stretch).rounded(.down) * Self.stretch
        if stretches.last?.from != from {
            stretches.append(CaptureTiming(from: from, seconds: 0, reads: 0, slow: 0, adapter: 0, paused: 0, front: 0))
        }
        let last = stretches.count - 1
        stretches[last].reads += 1
        stretches[last].slow += adapter > Self.slowRead ? 1 : 0
        stretches[last].adapter = Self.rounded(stretches[last].adapter + max(adapter, 0))
        stretches[last].paused = Self.rounded(stretches[last].paused + max(paused, 0))
        stretches[last].front += inFront ? 1 : 0
        stretches[last].seconds = Self.rounded(min(max(until - from, 0), Self.stretch))
    }

    /// To the millisecond: the sidecar is read by people too.
    private static func rounded(_ seconds: Double) -> Double {
        (seconds * 1000).rounded() / 1000
    }
}
