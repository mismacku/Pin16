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
    /// The recording being played back, by name, while the link is a replay and not the
    /// truck or the built-in demo data.
    @Published private(set) var replaying: String?
    /// True while the app is waiting, without having been asked, for the adapter used
    /// last to come into range. The link still reads as not connected, and anything the
    /// owner starts instead takes over.
    @Published private(set) var isWaitingForAdapter = false
    @Published private(set) var adapterName = ""
    @Published private(set) var voltage: Double?

    /// Latest decoded values by field name, in the rules file's own (metric) units.
    @Published private(set) var values: [String: Double] = [:]
    /// Why a block did not answer the last time it was read, by block key.
    @Published private(set) var blockErrors: [String: String] = [:]
    /// How many times a second the engine block is being read.
    @Published private(set) var updatesPerSecond: Double = 0
    /// The capture being recorded, if one is.
    @Published private(set) var recording: RecordingStatus?
    /// Why the last recording ended by itself, until the next one starts.
    @Published private(set) var recordingProblem: String?

    /// What the screens show of a recording under way.
    struct RecordingStatus: Equatable {
        let name: String
        let started: Date
        let blocks: Int
        var rows: Int
        /// Moments the driver has marked so far (see `mark`).
        var marks = 0
        /// The capture's CSV. Files that go with it (a GPS track, say) sit beside it,
        /// named `<name>.<what>.csv`.
        let csv: URL
    }

    @Published private(set) var storedCodes: [DTC] = []
    @Published private(set) var pendingCodes: [DTC] = []
    @Published private(set) var permanentCodes: [DTC] = []
    @Published private(set) var vin = ""
    @Published private(set) var calibrationIDs: [String] = []
    @Published private(set) var codesMessage = ""
    @Published private(set) var isReadingCodes = false
    @Published private(set) var isClearingCodes = false

    let logStore = LogStore()

    let rules: Rules
    let rulesError: String?
    /// What the screens list: every decoded field, then the values worked out from them
    /// and the phone's own readings (see "Hooks" below).
    @Published private(set) var fields: [Field]

    /// A step that works values out from the decoded ones and adds them, before the
    /// screens see any of them. It gets the latest values and the time of the reply.
    typealias Derivation = (_ values: inout [String: Double], _ now: Date) -> Void
    private var derivations: [Derivation] = []
    /// For each worked-out field, the read values it is worked out from (see `watchedPolls`).
    private var derivedSources: [String: Set<String>] = [:]

    private var session: ELM327Session?
    private var pollTask: Task<Void, Never>?
    private var failedReads = 0
    /// The file the recording under way is written to.
    private var capture: CaptureWriter?
    /// The marks made in the recording under way, in their own file beside it.
    private var markWriter: MarkWriter?
    /// While a recording plays back, the blocks it has replies for. The link then reads
    /// those blocks and no others (see `screenPolls`).
    private var replayBlocks: Set<Poll> = []
    /// The app is out of sight: behind another app, or the phone is locked.
    private var isInBackground = false
    /// Set when the owner disconnects from the truck by hand, so the app does not go
    /// straight back to it by itself.
    private var heldOff = false
    /// The values on the screen in front, or nil for the built-in Dash's (see `watch`).
    private var watchedFields: Set<String>?
    /// Lay `SampleDrive` over the demo's values. For screenshots.
    private let sampleDrive: Bool
    /// Have the demo adapter play `DemoDrive` in place of its one captured pass.
    private let demoDrive: Bool

    /// How many reads in a row may go unanswered before the link is given up.
    private static let failedReadLimit = 20
    /// The shortest time one read may take. The truck's adapter takes about this long by
    /// itself; the demo adapter answers at once and is held to the same pace.
    private static let minimumReadSeconds: TimeInterval = 0.07
    /// The values the built-in Dash shows that change quickly. Their blocks get the most
    /// reads while it is in front (see `PollSchedule`). Power and torque are worked out,
    /// and `watchedPolls` adds what they are worked out from: the engine block and the
    /// two air-fuel sensors, whose lambda has to be fresh for the fuel behind the figures
    /// (after the fuel cut on the overrun a stale one would halve them).
    private static let drivingFields: Set<String> = [
        "rpm", "maf", "speed", "gear_bits", "gear_commanded", "lockup",
        "four_wheel_drive", "low_range",
        PowerEstimate.engineField.name, PowerEstimate.torqueField.name,
    ]

    init(sampleDrive: Bool = false, demoDrive: Bool = false) {
        self.sampleDrive = sampleDrive
        self.demoDrive = demoDrive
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
        connect(
            to: demo ? DemoAdapter.makeTransport(driving: demoDrive) : BLETransport(), demo: demo, replaying: nil
        )
    }

    /// Connects to a transport that plays a recording back in place of the truck. The
    /// screens treat it as demo data; `replaying` carries the recording's name.
    ///
    /// `blocks` are the blocks the recording has replies for. Of the blocks only a
    /// recording reads (`StandardFields.recordingOnlyPolls`), the link reads those, so a
    /// recorded drive shows its misfire counts and the rest again, and never asks the
    /// replay for one it does not have.
    func connect(replaying transport: OBDTransport, name: String, blocks: Set<Poll> = []) {
        connect(to: transport, demo: true, replaying: name, blocks: blocks)
    }

    /// Goes back to the adapter used last without being asked: the app calls this when
    /// it opens and when it comes back to the front. It waits quietly until the adapter
    /// is in range, and shows nothing if that never happens.
    ///
    /// Nothing happens before the first connection by hand (there is no adapter to go
    /// back to), or once the owner has disconnected from the truck by hand, until they
    /// connect again or the app is next opened.
    func connectAutomatically() {
        guard !isWaitingForAdapter, !heldOff, !isInBackground, let known = BLETransport.remembered else { return }
        connect(to: BLETransport(waitingFor: known), demo: false, replaying: nil, quietly: true)
    }

    private func connect(
        to transport: OBDTransport, demo: Bool, replaying name: String?, blocks: Set<Poll> = [], quietly: Bool = false
    ) {
        switch link {
        case .connecting, .connected:
            return
        case .disconnected, .failed:
            break
        }
        // Whatever is asked for takes over from waiting for the adapter.
        stopWaiting()
        if quietly {
            isWaitingForAdapter = true
        } else {
            heldOff = false
            link = .connecting
        }
        replaying = name
        replayBlocks = name == nil ? [] : blocks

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
                self.isWaitingForAdapter = false
                self.link = .connected(demo: demo)
                self.startPolling(session)
            } catch {
                guard self.session === session else { return }
                await session.stop()
                self.session = nil
                self.replaying = nil
                self.replayBlocks = []
                if quietly {
                    // Nobody asked, so there is nothing to report.
                    self.isWaitingForAdapter = false
                } else {
                    self.link = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Gives up waiting for the adapter, if the app was.
    private func stopWaiting() {
        guard isWaitingForAdapter else { return }
        isWaitingForAdapter = false
        let closing = session
        session = nil
        Task {
            await closing?.stop()
        }
    }

    /// Closes the link because the owner asked. After leaving the truck this way the app
    /// does not go back to it by itself (see `connectAutomatically`).
    func disconnect() {
        if case .connected(let demo) = link, !demo {
            heldOff = true
        }
        close()
    }

    /// Closes the link, whoever asked.
    private func close() {
        stopWaiting()
        stopRecording()
        pollTask?.cancel()
        pollTask = nil
        let closing = session
        session = nil
        link = .disconnected
        replaying = nil
        replayBlocks = []
        // Nothing reads the recording-only blocks now, so their values would only go stale.
        dropRecordingOnlyValues()
        updatesPerSecond = 0
        Task {
            await closing?.stop()
        }
    }

    // MARK: Hooks
    //
    // What the features built on the live values plug into, so that each can live in its
    // own files. None of them sends anything the read-only policy does not already allow.

    /// Adds fields that are worked out from the decoded values (fuel economy, power),
    /// with the step that fills them in on every reply. The screens list them and they
    /// can go on a page like any other value. `sources` names the read values they are
    /// worked out from, so that a screen showing only these still has those read often.
    func addDerived(fields new: [Field], from sources: Set<String> = [], _ derivation: @escaping Derivation) {
        add(new)
        derivations.append(derivation)
        for field in new {
            derivedSources[field.name] = sources
        }
    }

    /// Adds fields whose values come from the phone itself (GPS, motion). Set them with
    /// `setSensorValues`.
    func addSensorFields(_ new: [Field]) {
        add(new)
    }

    /// Sets values that come from the phone's own sensors; nil clears one. They are kept
    /// through every reply from the truck, connected or not.
    func setSensorValues(_ changes: [String: Double?]) {
        var latest = values
        for (name, value) in changes {
            latest[name] = value
        }
        if latest != values {
            values = latest
        }
    }

    /// Runs read-only exchanges with the adapter alongside the live reads; the session
    /// takes commands one at a time, so they interleave safely. Throws with no link.
    func withSession<T>(_ body: (ELM327Session) async throws -> T) async throws -> T {
        guard isConnected, let session = session else {
            throw OBDError.notConnected
        }
        return try await body(session)
    }

    private func add(_ new: [Field]) {
        let taken = Set(fields.map(\.name))
        let fresh = new.filter { !taken.contains($0.name) }
        if !fresh.isEmpty {
            fields += fresh
        }
    }

    // MARK: Live data

    /// Tells the link whether the app is out of sight. Out of sight, a recording goes on
    /// and takes every read; with no recording, reading stops until the app is back.
    func setInBackground(_ hidden: Bool) {
        isInBackground = hidden
        if hidden {
            // Waiting is for when the app is in front. Out of sight it would take the
            // adapter's one connection every time the phone came near the truck.
            stopWaiting()
        }
    }

    /// Tells the link which values are on the screen in front, so the blocks that carry
    /// them are read most often. Nil is the built-in Dash.
    func watch(_ names: Set<String>?) {
        watchedFields = names
    }

    /// The blocks to favour for the screen in front. On the Data tab these include the
    /// recording-only blocks, which is harmless: the schedule picks only from its own
    /// blocks (`screenPolls`), and `watched` only orders them.
    private func watchedPolls() -> Set<Poll> {
        var names = watchedFields ?? Self.drivingFields
        if names.contains(BoostEstimate.field.name) {
            // Worked out from airflow and engine speed, which share the engine block.
            names.insert("rpm")
        }
        for (name, sources) in derivedSources where names.contains(name) {
            names.formUnion(sources)
        }
        return rules.polls(for: names)
    }

    /// The blocks the link reads for the screens' sake: those it reads with no recording
    /// running (`Rules.livePolls`), or, while a recording plays back, the blocks that
    /// recording has replies for, recording-only or not: the replay can answer nothing
    /// else, and a block it cannot answer would only show as an error and empty rows. A
    /// replay that did not say which blocks it holds is read like the truck. A recording
    /// under way reads its own blocks besides, through its `CaptureGather`.
    private func screenPolls() -> [Poll] {
        guard !replayBlocks.isEmpty else { return rules.livePolls }
        let live = rules.livePolls.filter { replayBlocks.contains($0) }
        let played = rules.polls.filter { StandardFields.recordingOnlyPolls.contains($0) && replayBlocks.contains($0) }
        return live + played
    }

    private func startPolling(_ session: ELM327Session) {
        pollTask?.cancel()
        failedReads = 0
        blockErrors = [:]
        let rules = self.rules
        let polls = screenPolls()

        pollTask = Task { @MainActor [weak self] in
            let engine = rules.polls(for: ["rpm"]).first
            // Every read for the screens, the first whole pass and the picks made beside a
            // recording among them, comes from these blocks alone.
            var schedule = PollSchedule(polls: polls, engine: engine)
            var meter = RateMeter()
            // The recording's rows being gathered, and whose turn the next read is.
            var pass: CaptureGather?
            var passWriter: CaptureWriter?
            var screensTurn = false
            var pacedReads = 0
            // Where the recording's time goes, for its sidecar (see `CaptureTiming`).
            var timing = CaptureTimingLog()

            while !Task.isCancelled {
                guard let watched = self?.watchedPolls() else { return }
                schedule.watched = watched
                let unseen = self?.isInBackground ?? false

                let writer = self?.capture
                if writer !== passWriter {
                    // A recording began or ended: start its first row, or drop a part row.
                    passWriter = writer
                    pass = writer.map { CaptureGather(polls: $0.polls, lead: $0.lead, rules: rules) }
                    screensTurn = false
                    pacedReads = 0
                    timing = CaptureTimingLog()
                }

                // What to read now, and whether it is the recording's next block.
                var reads: [Poll] = []
                var isForRow = false
                if let writer = writer, let gather = pass {
                    let wanted = gather.wanted
                    let pick: Poll?
                    if gather.isPaced {
                        // At the engine block's pace every read of the recording's goes
                        // on screen as well, and the engine block is half of them. So
                        // the screen wants a read of its own only for a block the
                        // recording leaves out: one read in four, if there is one.
                        pacedReads += 1
                        pick = pacedReads % 4 == 0 && !unseen
                            ? schedule.unloggedPick(logged: Set(writer.polls)) : nil
                    } else {
                        // A whole pass to a row. Recording and screen take turns, so
                        // neither sets the other's pace: the row is gathered a block at
                        // a time, and in between the screen gets a read of its own.
                        // With the app out of sight every read is the recording's.
                        pick = screensTurn && !unseen ? schedule.screenPick(logged: Set(writer.polls)) : nil
                        screensTurn.toggle()
                    }
                    if let pick = pick, pick != wanted {
                        reads = [pick]
                    } else {
                        reads = [wanted]
                        isForRow = true
                    }
                } else if unseen {
                    // Out of sight and not recording: leave the truck alone.
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                } else {
                    reads = schedule.next()
                }

                if reads.isEmpty {
                    // No rules, so nothing to read.
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }

                for poll in reads {
                    let asked = Date()
                    let result = await session.readBlocks([poll])
                    guard let self = self, !Task.isCancelled, self.session === session else { return }

                    // Each block goes on screen as it arrives, not at the end of a round.
                    let answered = self.apply(result, poll: poll)
                    guard self.session === session else { return } // given up meanwhile

                    if isForRow, let writer = writer, self.capture === writer,
                       let row = pass?.take(result.blocks[poll.key], asked: asked, captureStarted: writer.started) {
                        self.record(row, to: writer)
                    }

                    var paused = 0.0
                    if answered {
                        if engine == nil || poll == engine {
                            meter.mark()
                            let rate = (meter.perSecond * 10).rounded() / 10
                            if rate != self.updatesPerSecond {
                                self.updatesPerSecond = rate
                            }
                        }
                        let elapsed = Date().timeIntervalSince(asked)
                        if elapsed < Self.minimumReadSeconds {
                            paused = Self.minimumReadSeconds - elapsed
                            try? await Task.sleep(nanoseconds: UInt64(paused * 1_000_000_000))
                        }
                    } else if self.failedReads > 1 {
                        // Nothing is answering: do not hammer the link.
                        paused = 0.25
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }

                    if let writer = writer, self.capture === writer {
                        timing.note(
                            asked: asked.timeIntervalSince(writer.started),
                            until: Date().timeIntervalSince(writer.started),
                            adapter: result.seconds,
                            paused: paused,
                            inFront: !unseen
                        )
                        writer.timing = timing.stretches
                    }
                }
            }
        }
    }

    // MARK: Recording

    /// Whether a recording writes one row for each whole pass over its blocks, in place
    /// of a row at each read of the engine block (see `CapturePace`). The owner's
    /// setting, read when a recording starts.
    static let recordEvenlyKey = "recordEvenly"

    /// Starts recording `polls` into a new capture in `directory`, in the format the
    /// owner's analysis tools read (see `CaptureWriter`). Recording only writes down
    /// the replies to the same read-only requests. `list` says in words what was
    /// chosen, for the capture's sidecar.
    ///
    /// The rows are written at the engine block's pace, several a second, when the
    /// capture reads that block, unless the owner has asked for a whole pass to a row.
    func startRecording(name: String, list: String, polls: [Poll], in directory: URL) throws {
        guard isConnected, let session = session else {
            throw OBDError.notConnected
        }
        guard replaying == nil else {
            // Nothing played back may be written down as if it came from the truck.
            throw OBDError.transport("A recording being played back cannot be recorded.")
        }
        guard capture == nil else { return }
        let fallback = "drive-" + String(CaptureFormat.timestamp(Date(), timeZone: .current).dropFirst(11).prefix(5))
            .replacingOccurrences(of: ":", with: "")
        let writer = try CaptureWriter(
            directory: directory,
            name: CaptureFormat.fileName(name, fallback: fallback),
            polls: polls,
            lead: UserDefaults.standard.bool(forKey: Self.recordEvenlyKey)
                ? nil : CaptureGather.lead(for: polls, rules: rules),
            listName: list,
            tx: session.requestHeader,
            rx: session.responder,
            madeBy: Self.madeBy(adapter: adapterName)
        )
        capture = writer
        recordingProblem = nil
        recording = RecordingStatus(
            name: writer.name, started: writer.started, blocks: polls.count, rows: 0, csv: writer.csvURL
        )
    }

    /// Marks a moment in the recording under way: something felt or heard that is worth
    /// finding again. It goes in `<name>.marks.csv` beside the capture, which itself is
    /// left as it is. `time` is when the button was pressed, which for a tap on the
    /// watch is a little before it arrives here; a time outside the recording so far is
    /// taken as now. False if nothing is being recorded or the mark could not be written.
    @discardableResult
    func mark(at time: Date = Date(), source: DriveMark.Source) -> Bool {
        guard let capture = capture, recording != nil else { return false }
        let now = Date()
        let moment = (time >= capture.started && time <= now) ? time : now
        let writer = markWriter ?? MarkWriter(beside: capture.csvURL, started: capture.started)
        markWriter = writer
        do {
            try writer.write(at: moment, source: source)
        } catch {
            recordingProblem = "A mark could not be saved: \(error.localizedDescription)"
            return false
        }
        recording?.marks = writer.marks.count
        return true
    }

    /// Ends the recording. `problem` is what stopped it, if not the owner.
    func stopRecording(problem: String? = nil) {
        guard let writer = capture else { return }
        capture = nil
        recording = nil
        // The link reads the recording-only blocks for a recording alone: with it ended,
        // their values would stay as they were, so they go from the screens with it.
        dropRecordingOnlyValues()
        markWriter?.close()
        markWriter = nil
        do {
            try writer.finish(error: problem)
            if let problem = problem {
                recordingProblem = "\(writer.name) stopped: \(problem)"
            }
        } catch {
            recordingProblem = "\(writer.name) could not be finished: \(error.localizedDescription)"
        }
    }

    private func record(_ row: CaptureRow, to writer: CaptureWriter) {
        do {
            try writer.write(row)
            recording?.rows = writer.samples
        } catch {
            stopRecording(problem: error.localizedDescription)
        }
    }

    /// What goes in a capture's sidecar as its maker.
    private static func madeBy(adapter: String) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        let via = adapter.isEmpty ? "ELM327 adapter" : adapter
        return "Pin16 \(version) (\(build)) on iPhone, \(via) over Bluetooth"
    }

    /// Takes in one block's reply and shows its values. False if the block did not answer.
    private func apply(_ result: BlockReadResult, poll: Poll) -> Bool {
        if capture == nil && replaying == nil && StandardFields.recordingOnlyPolls.contains(poll) {
            // Read for a recording that has ended since it was asked for: what the block
            // brought went from the screens with the recording (see `stopRecording`).
            return !result.blocks.isEmpty
        }
        let problem = result.errors[poll.key]
        if blockErrors[poll.key] != problem {
            blockErrors[poll.key] = problem
        }

        guard !result.blocks.isEmpty else {
            failedReads += 1
            if failedReads >= Self.failedReadLimit {
                let reason = problem ?? "The ECU stopped answering."
                stopRecording(problem: reason)
                close()
                link = .failed(reason)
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
        let now = Date()
        for derivation in derivations {
            derivation(&latest, now)
        }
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

    /// Takes the values of the recording-only fields (`StandardFields.recordingOnly`) off
    /// the screens, with their blocks' errors, for when nothing reads those blocks any
    /// more. Every screen leaves out such a field while it has no value.
    private func dropRecordingOnlyValues() {
        let latest = values.filter { !StandardFields.isRecordingOnly($0.key) }
        if latest.count != values.count {
            values = latest
        }
        let blocks = Set(StandardFields.recordingOnlyPolls.map(\.key))
        let errors = blockErrors.filter { !blocks.contains($0.key) }
        if errors.count != blockErrors.count {
            blockErrors = errors
        }
    }

    // MARK: Fault codes and identification

    /// Clears the fault codes on the engine computer, then reads them again to show what
    /// is left. This is the one thing the app can change on the truck, and it is for the
    /// owner to ask for each time: the only caller is the confirmation on the Codes tab.
    /// Not while a recording is played back, when there is no truck on the other end.
    func clearCodes() async {
        guard let session = session, isConnected, replaying == nil,
              !isClearingCodes, !isReadingCodes else { return }
        isClearingCodes = true

        let outcome: String
        do {
            try await session.clearCodes()
            outcome = "Codes cleared."
        } catch OBDError.negativeResponse(_, let code) where code == 0x22 {
            outcome = "The ECU refused to clear the codes. Try with the ignition on and the engine stopped."
        } catch OBDError.responsePending {
            outcome = "The ECU took the request but did not confirm it in time. What it reports now is below."
        } catch {
            outcome = "The codes were not cleared: \(error.localizedDescription)"
        }

        isClearingCodes = false
        await readCodes()
        codesMessage = outcome + "\n" + codesMessage
    }

    /// Reads stored, pending and permanent codes, the VIN and the calibration ids.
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
