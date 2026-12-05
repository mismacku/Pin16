import Combine
import Foundation
import OBDCore
import SwiftUI

/// The app's state: the link, the latest pass of live data and the fault codes. The log
/// lives in `logStore`, so that a new log line does not redraw every screen.
@MainActor
final class AppModel: ObservableObject {

    enum LinkState: Equatable {
        case disconnected
        case connecting
        case connected(demo: Bool)
        case failed(String)
    }

    @Published private(set) var link: LinkState = .disconnected
    @Published private(set) var adapterName = ""
    @Published private(set) var voltage: Double?

    /// Latest decoded values by field name, in the rules file's own (metric) units.
    @Published private(set) var values: [String: Double] = [:]
    /// Why a block did not answer the last time it was read, by block key.
    @Published private(set) var blockErrors: [String: String] = [:]
    /// How many times a second the engine block is being read.
    @Published private(set) var updatesPerSecond: Double = 0

    @Published private(set) var storedCodes: [DTC] = []
    @Published private(set) var pendingCodes: [DTC] = []
    @Published private(set) var permanentCodes: [DTC] = []
    @Published private(set) var vin = ""
    @Published private(set) var calibrationIDs: [String] = []
    @Published private(set) var codesMessage = ""
    @Published private(set) var isReadingCodes = false

    let logStore = LogStore()

    let rules: Rules
    let rulesError: String?
    /// What the screens list: every decoded field, then the values worked out from them.
    let fields: [Field]

    private var session: ELM327Session?
    private var pollTask: Task<Void, Never>?
    private var failedReads = 0
    /// The values on the screen in front, or nil for the built-in Dash's (see `watch`).
    private var watchedFields: Set<String>?
    /// Lay `SampleDrive` over the demo's values. For screenshots.
    private let sampleDrive: Bool

    /// How many reads in a row may go unanswered before the link is given up.
    private static let failedReadLimit = 20
    /// The shortest time one read may take. The truck's adapter takes about this long by
    /// itself; the demo adapter answers at once and is held to the same pace.
    private static let minimumReadSeconds: TimeInterval = 0.07
    /// The values the built-in Dash shows that change quickly. Their blocks get the most
    /// reads while it is in front (see `PollSchedule`).
    private static let drivingFields: Set<String> = [
        "rpm", "load", "throttle", "maf", "speed", "gear_bits", "gear_commanded", "lockup",
    ]

    init(sampleDrive: Bool = false) {
        self.sampleDrive = sampleDrive
        do {
            rules = try Rules.bundled().addingStandardFields()
            rulesError = nil
        } catch {
            rules = Rules(fields: [])
            rulesError = error.localizedDescription
        }
        fields = rules.fields + [BoostEstimate.field]
    }

    var isConnected: Bool {
        if case .connected = link { return true }
        return false
    }

    // MARK: Link

    /// Connects to the adapter, or to the built-in demo adapter (no radio, no truck).
    func connect(demo: Bool) {
        switch link {
        case .connecting, .connected:
            return
        case .disconnected, .failed:
            break
        }
        link = .connecting

        let transport: OBDTransport = demo ? DemoAdapter.makeTransport() : BLETransport()
        let session = ELM327Session(transport: transport)
        self.session = session

        // The model lives as long as the app, so this short task may hold it; the log
        // handler outlives the task and must not.
        Task { @MainActor [self] in
            await session.setLogHandler { [weak self] entry in
                Task { @MainActor in
                    self?.logStore.append(entry)
                }
            }
            do {
                try await session.start()
                guard self.session === session else { return } // disconnected meanwhile
                self.adapterName = (try? await session.adapterIdentity()) ?? ""
                self.voltage = try? await session.adapterVoltage()
                self.link = .connected(demo: demo)
                self.startPolling(session)
            } catch {
                guard self.session === session else { return }
                await session.stop()
                self.session = nil
                self.link = .failed(error.localizedDescription)
            }
        }
    }

    func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        let closing = session
        session = nil
        link = .disconnected
        updatesPerSecond = 0
        Task {
            await closing?.stop()
        }
    }

    // MARK: Live data

    /// Tells the link which values are on the screen in front, so the blocks that carry
    /// them are read most often. Nil is the built-in Dash.
    func watch(_ names: Set<String>?) {
        watchedFields = names
    }

    /// The blocks to favour for the screen in front.
    private func watchedPolls() -> Set<Poll> {
        var names = watchedFields ?? Self.drivingFields
        if names.contains(BoostEstimate.field.name) {
            // Worked out from airflow and engine speed, which share the engine block.
            names.insert("rpm")
        }
        return rules.polls(for: names)
    }

    private func startPolling(_ session: ELM327Session) {
        pollTask?.cancel()
        failedReads = 0
        blockErrors = [:]
        let rules = self.rules

        pollTask = Task { @MainActor [weak self] in
            let engine = rules.polls(for: ["rpm"]).first
            var schedule = PollSchedule(polls: rules.polls, engine: engine)
            var meter = RateMeter()

            while !Task.isCancelled {
                guard let watched = self?.watchedPolls() else { return }
                schedule.watched = watched
                let polls = schedule.next()
                if polls.isEmpty {
                    // No rules, so nothing to read.
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }

                for poll in polls {
                    let started = Date()
                    let result = await session.readBlocks([poll])
                    guard let self = self, !Task.isCancelled, self.session === session else { return }

                    // Each block goes on screen as it arrives, not at the end of a round.
                    let answered = self.apply(result, poll: poll)
                    guard self.session === session else { return } // given up meanwhile

                    if answered {
                        if engine == nil || poll == engine {
                            meter.mark()
                            let rate = (meter.perSecond * 10).rounded() / 10
                            if rate != self.updatesPerSecond {
                                self.updatesPerSecond = rate
                            }
                        }
                        let elapsed = Date().timeIntervalSince(started)
                        if elapsed < Self.minimumReadSeconds {
                            let pause = Self.minimumReadSeconds - elapsed
                            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                        }
                    } else if self.failedReads > 1 {
                        // Nothing is answering: do not hammer the link.
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
            }
        }
    }

    /// Takes in one block's reply and shows its values. False if the block did not answer.
    private func apply(_ result: BlockReadResult, poll: Poll) -> Bool {
        let problem = result.errors[poll.key]
        if blockErrors[poll.key] != problem {
            blockErrors[poll.key] = problem
        }

        guard !result.blocks.isEmpty else {
            failedReads += 1
            if failedReads >= Self.failedReadLimit {
                disconnect()
                link = .failed(problem ?? "The ECU stopped answering.")
            }
            return false
        }

        failedReads = 0
        // Work on a copy and publish once, so a reply redraws the screens once.
        var latest = values
        // The other blocks' values stay as they were last read.
        latest.merge(rules.decode(result.blocks)) { _, new in new }
        // Worked out on the phone from the values above; nil (no entry) until all are in.
        latest[BoostEstimate.field.name] = BoostEstimate.boost(from: latest)
        // The catalyst temperatures are the ECU's model, which is stale until the engine runs.
        latest = ModelledValues.withoutStale(latest)
        // For screenshots, and only ever over the demo's values.
        if sampleDrive, case .connected(let demo) = link, demo {
            latest.merge(SampleDrive.values) { _, new in new }
        }
        if latest != values {
            values = latest
        }
        return true
    }

    // MARK: Fault codes and identification

    /// Reads stored, pending and permanent codes, the VIN and the calibration ids.
    /// Reading is all this app does with codes: it cannot clear them.
    func readCodes() async {
        guard let session = session, isConnected, !isReadingCodes else { return }
        isReadingCodes = true
        defer { isReadingCodes = false }

        var problems: [String] = []

        do { storedCodes = try await session.readCodes(service: 0x03) }
        catch { problems.append("Stored: \(error.localizedDescription)") }

        do { pendingCodes = try await session.readCodes(service: 0x07) }
        catch { problems.append("Pending: \(error.localizedDescription)") }

        do { permanentCodes = try await session.readCodes(service: 0x0A) }
        catch { problems.append("Permanent: \(error.localizedDescription)") }

        if let vin = try? await session.readVIN() { self.vin = vin }
        if let ids = try? await session.readCalibrationIDs() { calibrationIDs = ids }
        voltage = (try? await session.adapterVoltage()) ?? voltage

        if problems.isEmpty {
            let time = Date().formatted(date: .omitted, time: .standard)
            codesMessage = "Read at \(time)"
        } else {
            codesMessage = problems.joined(separator: "\n")
        }
    }
}
