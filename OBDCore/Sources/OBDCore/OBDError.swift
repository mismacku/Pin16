import Foundation

/// Everything that can go wrong between the app and the truck.
public enum OBDError: Error, Equatable {
    /// The request or adapter command is not on the read-only list. Nothing was sent.
    case notReadOnly(String)
    /// The adapter answered with a status text instead of data ("NO DATA", "CAN ERROR", "?"...).
    case adapter(String)
    /// The ECU refused the request (7F <service> <code>).
    case negativeResponse(service: UInt8, code: UInt8)
    /// The ECU said "response pending" (7F xx 78) and no final answer followed.
    case responsePending
    /// The adapter returned data, but none of it answers this request.
    case noReply
    /// The adapter's output could not be parsed.
    case malformed(String)
    /// No prompt came back from the adapter in time.
    case timeout
    /// The Bluetooth link is not up.
    case notConnected
    /// The Bluetooth layer reported a failure.
    case transport(String)
}

extension OBDError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notReadOnly(let why):
            return why
        case .adapter(let text):
            return text
        case .negativeResponse(let service, let code):
            return "The ECU refused service \(ReadOnlyPolicy.hex([service])) (code \(ReadOnlyPolicy.hex([code])))"
        case .responsePending:
            return "The ECU answered \"response pending\" and then nothing"
        case .noReply:
            return "No matching reply from the ECU"
        case .malformed(let why):
            return "Unreadable reply: \(why)"
        case .timeout:
            return "The adapter did not answer in time"
        case .notConnected:
            return "Not connected to the adapter"
        case .transport(let why):
            return why
        }
    }
}
