import Combine
import Foundation
import OBDCore

/// Plays a recording back on every screen, as if the truck were driving it again.
///
/// It reads the recording, starts a `ReplayClock`, and connects the model to a
/// `ReplayTransport` in place of the adapter. The model's poll loop then asks for blocks
/// as it always does, through `ELM327Session` and its read-only checks, and gets the
/// recorded replies from the row at the clock's position. Nothing goes to any truck. It
/// also asks for the blocks only a recording reads (misfire counts and the like), those
/// the recording has replies for and no others.
///
/// What the screens show of it (position, length, paused) is published a few times a
/// second rather than continuously, as `LogStore` does with the log.
@MainActor
final class PlaybackController: ObservableObject {

    enum PlaybackError: LocalizedError {
        case connectedToTruck
        case busy
        case empty
        case nothingToShow

        var errorDescription: String? {
            switch self {
            case .connectedToTruck:
                return "Disconnect first: a recording cannot be played while the app is connected."
            case .busy:
                return "The app is still connecting. Try again in a moment."
            case .empty:
                return "This recording has no rows to play."
            case .nothingToShow:
                return "This recording has none of the blocks the gauges read."
            }
        }
    }

    /// The speeds on offer: recorded seconds each real second.
    static let rates: [Double] = [1, 2, 4]

    /// The recording being played, or nil.
    @Published private(set) var recording: Recording?
    /// Seconds into the recording.
    @Published private(set) var position: TimeInterval = 0
    /// Seconds from its start to its last row.
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isPaused = false
    /// Recorded seconds each real second while playing.
    @Published var rate: Double = 1 {
        didSet {
            applyRate()
        }
    }
    /// Why the last playback ended by itself, until the next one starts.
    @Published private(set) var problem: String?

    private weak var model: AppModel?
    private var clock: ReplayClock?
    private var ticker: Task<Void, Never>?
    private var watching: AnyCancellable?
    /// The clock is held at the start until the replay link is up, so the first second
    /// of the drive is not spent on the adapter's set-up.
    private var isWaitingForLink = false

    private static let tickNanoseconds: UInt64 = 250_000_000

    /// Watches the model's link, to start the clock when the replay link is up and to
    /// notice when it ends, whatever ended it.
    func attach(to model: AppModel) {
        self.model = model
        watching = model.$link.sink { [weak self] _ in
            // The publisher fires before the change lands: look once it has.
            Task { @MainActor in
                self?.linkChanged()
            }
        }
    }

    /// True while connected to the truck or the demo data, when playing needs the link
    /// to be given up first.
    var mustDisconnectFirst: Bool {
        guard let model = model else { return false }
        return model.isConnected && model.replaying == nil
    }

    /// True once the position has reached the end.
    var isAtEnd: Bool {
        duration > 0 && position >= duration
    }

    // MARK: Control

    /// Reads the recording and plays it on every screen from the start. Another
    /// recording already playing is stopped first; a link to the truck is not, and must
    /// be disconnected by the caller (see `mustDisconnectFirst`).
    func play(_ recording: Recording) throws {
        guard let model = model else { return }
        if mustDisconnectFirst {
            throw PlaybackError.connectedToTruck
        }
        if case .connecting = model.link, model.replaying == nil {
            throw PlaybackError.busy
        }

        let reading = try recording.read()
        guard !reading.rows.isEmpty else {
            throw PlaybackError.empty
        }
        // The blocks read for the screens with no recording running. A recording that
        // holds only blocks read for recordings is refused: the screens' reads would all
        // go unanswered until the link gave up.
        let gaugeBlocks = Set(model.rules.livePolls.map(\.key))
        guard !gaugeBlocks.isDisjoint(with: reading.blocks) else {
            throw PlaybackError.nothingToShow
        }

        if model.replaying != nil {
            model.disconnect()
        }
        finish()

        let clock = ReplayClock(duration: reading.duration, rate: 0)
        self.clock = clock
        self.recording = recording
        duration = reading.duration
        position = 0
        isPaused = false
        problem = nil
        isWaitingForLink = true

        model.connect(
            replaying: ReplayTransport.make(reading, clock: clock),
            name: recording.name,
            blocks: Self.answeredBlocks(in: reading)
        )
        startTicker()
    }

    /// The blocks with at least one reply in the recording. A column that only ever holds
    /// `ERR` is left out: the replay could only answer `NO DATA` for it.
    static func answeredBlocks(in reading: CaptureReading) -> Set<Poll> {
        var answered = Set<Poll>()
        for key in reading.blocks {
            guard let poll = Poll(key: key) else { continue }
            if reading.rows.contains(where: { (row: CaptureReadRow) in row.replies[key] != nil }) {
                answered.insert(poll)
            }
        }
        return answered
    }

    func pause() {
        isPaused = true
        applyRate()
    }

    /// Plays on; from the start again if it had reached the end.
    func resume() {
        if isAtEnd {
            seek(to: 0)
        }
        isPaused = false
        applyRate()
    }

    func seek(to seconds: TimeInterval) {
        guard let clock = clock else { return }
        clock.seek(to: seconds)
        position = clock.position
    }

    /// Ends the playback and the replay link.
    func stop() {
        if model?.replaying != nil {
            model?.disconnect()
        }
        finish()
    }

    // MARK: Inside

    private func applyRate() {
        clock?.rate = isPaused || isWaitingForLink ? 0 : rate
    }

    private func linkChanged() {
        guard let model = model, recording != nil else { return }
        if model.replaying == nil {
            // Ended by the model: given up, failed, or another link was asked for.
            if case .failed(let reason) = model.link {
                problem = "Playback stopped: \(reason)"
            }
            finish()
        } else if model.isConnected && isWaitingForLink {
            isWaitingForLink = false
            clock?.seek(to: 0)
            applyRate()
        }
    }

    private func finish() {
        ticker?.cancel()
        ticker = nil
        clock = nil
        recording = nil
        position = 0
        duration = 0
        isPaused = false
        isWaitingForLink = false
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.tickNanoseconds)
                guard let self = self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        guard let clock = clock else { return }
        let now = clock.position
        if now != position {
            position = now
        }
        if clock.isAtEnd && !isPaused && !isWaitingForLink {
            // Hold at the end, so play starts it again.
            pause()
        }
    }
}
