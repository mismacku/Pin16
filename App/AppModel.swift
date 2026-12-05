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
    @Published private(set) var passesPerSecond: Double = 0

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
    private var emptyPasses = 0
    /// Lay `SampleDrive` over the demo's values. For screenshots.
    private let sampleDrive: Bool

    private static let emptyPassLimit = 5
    /// The shortest time one pass over the blocks may take: at most five passes a second.
    private static let minimumPassSeconds: TimeInterval = 0.2
    /// The values watched while driving. The blocks that carry them are read on every
    /// pass; the other blocks take turns, one a pass (see `PollSchedule`).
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
        passesPerSecond = 0
        Task {
            await closing?.stop()
        }
    }

    // MARK: Live data

    private func startPolling(_ session: ELM327Session) {
        pollTask?.cancel()
        emptyPasses = 0
        blockErrors = [:]
        let rules = self.rules

        pollTask = Task { @MainActor [weak self] in
            var schedule = PollSchedule(polls: rules.polls, fast: rules.polls(for: Self.drivingFields))
            while !Task.isCancelled {
                let started = Date()
                let polls = schedule.next()
                let result = await session.readBlocks(polls)
                guard let self = self, !Task.isCancelled, self.session === session else { return }
                let elapsed = Date().timeIntervalSince(started)
                self.apply(result, polls: polls, seconds: max(elapsed, Self.minimumPassSeconds))

                if result.blocks.isEmpty {
                    // Nothing answered: do not hammer the link.
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                } else if elapsed < Self.minimumPassSeconds {
                    // A fast link (the demo adapter answers at once) would otherwise redraw
                    // the screen hundreds of times a second.
                    let pause = Self.minimumPassSeconds - elapsed
                    try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                }
            }
        }
    }

    private func apply(_ result: BlockReadResult, polls: [Poll], seconds: TimeInterval) {
        // A pass reads only some of the blocks, so keep the others' errors as they were.
        var errors = blockErrors
        for poll in polls {
            errors[poll.key] = result.errors[poll.key]
        }
        if errors != blockErrors {
            blockErrors = errors
        }

        guard !result.blocks.isEmpty else {
            emptyPasses += 1
            passesPerSecond = 0
            if emptyPasses >= Self.emptyPassLimit {
                let reason = result.errors.values.first ?? "The ECU stopped answering."
                disconnect()
                link = .failed(reason)
            }
            return
        }

        emptyPasses = 0
        // Work on a copy and publish once, so a pass redraws the screens once.
        var latest = values
        // Keep the last value of a field whose block was not read, or missed, this pass.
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
        passesPerSecond = seconds > 0 ? 1 / seconds : 0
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
