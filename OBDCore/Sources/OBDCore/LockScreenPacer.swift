import Foundation

/// Decides when the Lock Screen's Live Activity is worth updating, and when an update
/// should alert.
///
/// Values arrive several times a second, but the system may hold back updates it
/// considers too frequent, and a temperature in whole degrees rarely changes that fast.
/// So an update goes only when what the Lock Screen shows has changed, and at most once
/// every `minimumInterval`. Two changes go at once, whatever the pace: an alarm going up
/// or down, and a new mark (the owner has just tapped Mark and is looking for the count
/// to move). An alarm appearing, or changing to another, alerts: the screen lights and
/// the Dynamic Island expands.
///
/// Each update carries a stale date a little way ahead, so the Lock Screen can say when
/// the figures have stopped coming. A figure that holds steady would let that date pass
/// with nothing wrong, so an unchanged status is sent again once `refreshInterval` has
/// gone by since the last update, to move the stale date on. That still needs a value
/// to arrive: when none do, nothing is sent and the Lock Screen goes stale, as it should.
///
/// A plain value with the clock passed in, so every rule can be tested.
public struct LockScreenPacer: Sendable {

    /// An update to send.
    public struct Update: Equatable, Sendable {
        public let status: LockScreenStatus
        /// Light the screen and expand the Dynamic Island for it.
        public let alert: Bool
    }

    /// The shortest time between two updates, in seconds, apart from an alarm or a mark.
    public let minimumInterval: TimeInterval
    /// How long an unchanged status goes before it is sent again, in seconds.
    public let refreshInterval: TimeInterval

    /// What was sent last, and when.
    public private(set) var lastSent: LockScreenStatus?
    public private(set) var lastSentAt: Date?

    public init(minimumInterval: TimeInterval = 2, refreshInterval: TimeInterval = 15) {
        self.minimumInterval = minimumInterval
        self.refreshInterval = refreshInterval
    }

    /// Offers the status as it stands at `now`. Returns the update to send, and counts
    /// it as sent, or nil when it is not worth sending yet.
    public mutating func offer(_ status: LockScreenStatus, at now: Date) -> Update? {
        guard let last = lastSent, let lastAt = lastSentAt else {
            return send(status, at: now, alert: status.alarm != nil)
        }
        let newAlarm = status.alarm != nil && status.alarm != last.alarm
        if status.alarm != last.alarm || status.marks != last.marks {
            return send(status, at: now, alert: newAlarm)
        }
        let elapsed = now.timeIntervalSince(lastAt)
        // A clock set back is no reason to wait: take it as time enough.
        let due: (TimeInterval) -> Bool = { interval in elapsed < 0 || elapsed >= interval }
        if status != last {
            return due(minimumInterval) ? send(status, at: now, alert: false) : nil
        }
        return due(refreshInterval) ? send(status, at: now, alert: false) : nil
    }

    /// Forgets what was sent, for a new Live Activity.
    public mutating func reset() {
        lastSent = nil
        lastSentAt = nil
    }

    private mutating func send(_ status: LockScreenStatus, at now: Date, alert: Bool) -> Update {
        lastSent = status
        lastSentAt = now
        return Update(status: status, alert: alert)
    }
}
