import Combine
import Foundation
import OBDCore
import SwiftUI

/// The app's state: the link, the latest pass of live data, the fault codes and the log.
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
    /// Why a block is missing from the latest pass, by block key.
    @Published private(set) var blockErrors: [String: String] = [:]
    @Published private(set) var passesPerSecond: Double = 0

    @Published private(set) var storedCodes: [DTC] = []
    @Published private(set) var pendingCodes: [DTC] = []
    @Published private(set) var permanentCodes: [DTC] = []
    @Published private(set) var vin = ""
    @Published private(set) var calibrationIDs: [String] = []
    @Published private(set) var codesMessage = ""
    @Published private(set) var isReadingCodes = false

    @Published private(set) var log: [ELM327Session.LogEntry] = []

    let rules: Rules
    let rulesError: String?
    /// What the screens list: every decoded field, then the values worked out from them.
    let fields: [Field]

    private var session: ELM327Session?
    private var pollTask: Task<Void, Never>?
    private var emptyPasses = 0

    private static let logLimit = 400
    private static let emptyPassLimit = 5
    /// The shortest time one pass over the blocks may take: at most five passes a second.
    private static let minimumPassSeconds: TimeInterval = 0.2

    init() {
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
                    self?.append(entry)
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
        let polls = rules.polls

        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let started = Date()
                let result = await session.readBlocks(polls)
                guard let self = self, !Task.isCancelled, self.session === session else { return }
                let elapsed = Date().timeIntervalSince(started)
                self.apply(result, seconds: max(elapsed, Self.minimumPassSeconds))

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

    private func apply(_ result: BlockReadResult, seconds: TimeInterval) {
        blockErrors = result.errors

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
        // Keep the last value of a field whose block missed this pass.
        values.merge(rules.decode(result.blocks)) { _, new in new }
        // Worked out on the phone from the values above; nil (no entry) until all are in.
        values[BoostEstimate.field.name] = BoostEstimate.boost(from: values)
        // The catalyst temperatures are the ECU's model, which is stale until the engine runs.
        values = ModelledValues.withoutStale(values)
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

    // MARK: Log

    private func append(_ entry: ELM327Session.LogEntry) {
        log.append(entry)
        if log.count > Self.logLimit {
            log.removeFirst(log.count - Self.logLimit)
        }
    }

    func clearLog() {
        log.removeAll()
    }
}
