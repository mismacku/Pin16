import Foundation

/// A byte pipe to an ELM327-style adapter. The app's Bluetooth LE link and the demo
/// adapter both implement it; `ELM327Session` is its only user.
public protocol OBDTransport: AnyObject, Sendable {
    /// Bytes from the adapter, in arrival order. Finishes when the link drops.
    var incoming: AsyncStream<Data> { get }

    /// Brings the link up. Returns once the adapter can be written to.
    func connect() async throws

    /// Sends bytes to the adapter.
    func write(_ data: Data) async throws

    /// Tears the link down.
    func disconnect()
}

/// A transport with no radio: each command line goes to `respond`, and what it returns
/// comes back as the adapter's output, followed by the `>` prompt.
///
/// It backs the demo mode and the tests. `sent` records every command line, which is how
/// the tests prove a refused request never reached the adapter.
public final class ScriptedTransport: OBDTransport, @unchecked Sendable {
    public let incoming: AsyncStream<Data>

    private let continuation: AsyncStream<Data>.Continuation
    private let respond: @Sendable (String) -> String
    private let lock = NSLock()
    private var partialLine = ""
    private var sentLines: [String] = []

    public init(respond: @escaping @Sendable (String) -> String) {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
        self.incoming = stream
        self.continuation = continuation
        self.respond = respond
    }

    /// Every command line written so far, without the trailing carriage return.
    public var sent: [String] {
        lock.withLock { sentLines }
    }

    public func connect() async throws {}

    public func write(_ data: Data) async throws {
        let text = String(decoding: data, as: UTF8.self)
        let commands: [String] = lock.withLock {
            var complete: [String] = []
            for scalar in text.unicodeScalars {
                if scalar == "\r" {
                    complete.append(partialLine)
                    sentLines.append(partialLine)
                    partialLine = ""
                } else {
                    partialLine.unicodeScalars.append(scalar)
                }
            }
            return complete
        }

        for command in commands {
            let output = Data((respond(command) + "\r\r>").utf8)
            // Deliver in two pieces, the way Bluetooth notifications split a reply.
            let middle = output.count / 2
            continuation.yield(output.subdata(in: 0..<middle))
            continuation.yield(output.subdata(in: middle..<output.count))
        }
    }

    public func disconnect() {
        continuation.finish()
    }
}
