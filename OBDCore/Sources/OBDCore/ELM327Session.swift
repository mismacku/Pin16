import Foundation

/// The one conversation with the adapter.
///
/// Everything the app sends goes through `adapter(_:)` or `request(_:)`, and both check
/// `ReadOnlyPolicy` before a byte is written. The single exception is `clearCodes()`,
/// which sends the one fixed request the policy names and takes nothing from its caller.
/// Commands run one at a time, in the order they were asked for.
public actor ELM327Session {

    public enum Direction: String, Sendable {
        case tx
        case rx
    }

    /// One line of the conversation, for the on-screen log.
    public struct LogEntry: Identifiable, Sendable {
        public let id: UUID
        public let date: Date
        public let direction: Direction
        public let text: String

        public init(direction: Direction, text: String) {
            self.id = UUID()
            self.date = Date()
            self.direction = direction
            self.text = text
        }
    }

    /// The 11-bit id requests are sent to. The 1GR-FE's ECM (which also runs the
    /// automatic transmission) listens on 7E0.
    public nonisolated let requestHeader: UInt32
    /// The id the ECM answers from.
    public nonisolated let responder: UInt32

    private let transport: OBDTransport
    private var buffer = Data()
    private var waiter: CheckedContinuation<String, Error>?
    private var waiterToken = 0
    private var readerTask: Task<Void, Never>?
    private var tail: Task<Void, Never>?
    private var logHandler: (@Sendable (LogEntry) -> Void)?

    public init(transport: OBDTransport, requestHeader: UInt32 = 0x7E0, responder: UInt32 = 0x7E8) {
        self.transport = transport
        self.requestHeader = requestHeader
        self.responder = responder
    }

    /// Receives every command sent and every reply read.
    public func setLogHandler(_ handler: (@Sendable (LogEntry) -> Void)?) {
        logHandler = handler
    }

    // MARK: Lifecycle

    /// Connects, then sets the adapter up for this truck: echo, linefeeds and spaces off,
    /// CAN headers on, ISO 15765-4 CAN (11-bit, 500 kbaud), requests addressed to the ECM.
    public func start() async throws {
        try await transport.connect()

        let stream = transport.incoming
        readerTask = Task { [weak self] in
            for await chunk in stream {
                await self?.ingest(chunk)
            }
            await self?.linkDropped()
        }

        // Let anything the adapter printed on connect arrive, so it is not taken for a reply.
        try? await Task.sleep(nanoseconds: 300_000_000)

        // The first command after a Bluetooth connect is sometimes lost; ask twice.
        do {
            try await adapter("ATZ", timeout: 6)
        } catch OBDError.timeout {
            try await adapter("ATZ", timeout: 6)
        }
        try await adapter("ATE0")
        try await adapter("ATL0")
        try await adapter("ATS0")
        try await adapter("ATH1")
        try await adapter("ATSP6")
        try await adapter(String(format: "ATSH%03X", requestHeader))
        // Narrowing the receive filter is a refinement some clones do not support.
        _ = try? await adapter(String(format: "ATCRA%03X", responder))
    }

    public func stop() {
        readerTask?.cancel()
        readerTask = nil
        transport.disconnect()
        linkDropped()
    }

    // MARK: Sending

    /// Sends one adapter set-up command and returns the lines it printed.
    @discardableResult
    public func adapter(_ command: String, timeout: TimeInterval = 3) async throws -> [String] {
        try ReadOnlyPolicy.check(adapterCommand: command)
        let lines = try await exchange(command, timeout: timeout)
        if lines.contains("?") {
            throw OBDError.adapter("The adapter did not understand \(command)")
        }
        return lines
    }

    /// Sends one read-only request to the ECM and returns the reply data: everything
    /// after the positive-response byte, starting with the echoed PID or block id.
    public func request(_ bytes: [UInt8], timeout: TimeInterval = 3) async throws -> [UInt8] {
        try ReadOnlyPolicy.check(request: bytes)
        return try await send(bytes, timeout: timeout)
    }

    /// Clears the fault codes: the one thing this app can change on the truck.
    ///
    /// Sends `ReadOnlyPolicy.clearCodesRequest` (service 04) and nothing else; there is
    /// no argument through which a caller could send anything different. The ECM then
    /// forgets its stored and pending codes, the freeze frame, and the on-board
    /// monitors' results and readiness, and puts the check-engine lamp out. Permanent
    /// codes are not cleared this way: the ECM drops those itself once the fault has
    /// stayed away.
    ///
    /// Returns once the ECM has confirmed. It may refuse (`OBDError.negativeResponse`,
    /// code 22 when the conditions are not right, usually because the engine is running).
    /// It is for the owner to ask for, each time: call it only from the confirmation on
    /// the Codes tab, never from anything that runs by itself.
    public func clearCodes(timeout: TimeInterval = 5) async throws {
        _ = try await send(ReadOnlyPolicy.clearCodesRequest, timeout: timeout)
    }

    /// Puts one request on the bus and returns the reply data. Private so that the only
    /// ways in are `request(_:)`, which checks the policy, and `clearCodes()`, which
    /// sends one fixed request.
    private func send(_ bytes: [UInt8], timeout: TimeInterval) async throws -> [UInt8] {
        let command = bytes.map { String(format: "%02X", $0) }.joined()
        let lines = try await exchange(command, timeout: timeout)

        if let problem = ELMParser.adapterError(in: lines) {
            throw OBDError.adapter(problem)
        }
        let frames = lines.compactMap { ELMParser.frame(fromLine: $0) }
        let messages = try ELMParser.messages(from: frames, responder: responder)
        return try ELMParser.reply(to: bytes, in: messages)
    }

    // MARK: One command at a time

    /// Queues the command behind whatever is already in flight.
    private func exchange(_ command: String, timeout: TimeInterval) async throws -> [String] {
        let previous = tail
        let work = Task { () async throws -> [String] in
            _ = await previous?.value
            return try await self.perform(command, timeout: timeout)
        }
        tail = Task {
            _ = try? await work.value
        }
        return try await work.value
    }

    private func perform(_ command: String, timeout: TimeInterval) async throws -> [String] {
        buffer.removeAll(keepingCapacity: true)
        log(.tx, command)
        try await transport.write(Data((command + "\r").utf8))

        let raw = try await waitForPrompt(timeout: timeout)
        // With echo still on (before ATE0 takes effect) the first line is the command.
        let lines = ELMParser.lines(raw).filter { $0 != command }
        log(.rx, lines.joined(separator: " | "))
        return lines
    }

    /// Waits for the adapter's `>` prompt, which ends every reply.
    private func waitForPrompt(timeout: TimeInterval) async throws -> String {
        if let complete = takeReply() {
            return complete
        }

        waiterToken += 1
        let token = waiterToken
        let timer = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            } catch {
                return // cancelled: the reply arrived
            }
            await self?.expire(token)
        }
        defer { timer.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            waiter = continuation
        }
    }

    // MARK: Receiving

    private func ingest(_ chunk: Data) {
        buffer.append(chunk)
        guard let waiting = waiter, let complete = takeReply() else { return }
        waiter = nil
        waiting.resume(returning: complete)
    }

    /// Removes and returns everything up to the first prompt, if one has arrived.
    private func takeReply() -> String? {
        guard let prompt = buffer.firstIndex(of: 0x3E) else { return nil } // ">"
        let text = String(decoding: buffer[buffer.startIndex..<prompt], as: UTF8.self)
        buffer.removeSubrange(buffer.startIndex...prompt)
        return text
    }

    private func expire(_ token: Int) {
        guard token == waiterToken, let waiting = waiter else { return }
        waiter = nil
        waiting.resume(throwing: OBDError.timeout)
    }

    private func linkDropped() {
        guard let waiting = waiter else { return }
        waiter = nil
        waiting.resume(throwing: OBDError.notConnected)
    }

    private func log(_ direction: Direction, _ text: String) {
        logHandler?(LogEntry(direction: direction, text: text))
    }
}
