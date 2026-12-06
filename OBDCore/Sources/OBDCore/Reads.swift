import Foundation

/// What one pass over the live-data blocks brought back.
public struct BlockReadResult: Sendable {
    /// Reply data by block key ("2101"), starting with the echoed block id.
    public var blocks: [String: [UInt8]] = [:]
    /// Why a block is missing, by block key.
    public var errors: [String: String] = [:]
    /// How long the reads took inside the session, from the first request going out to
    /// the last reply being read: the adapter's and the truck's time, not the app's.
    public var seconds: TimeInterval = 0

    public init() {}
}

/// The reads the app is built from. Each is one or more requests from the read-only list.
/// Clearing codes is not here: it is `ELM327Session.clearCodes()`, beside `request(_:)`.
extension ELM327Session {

    /// Reads each block once, in order. A block that fails is reported and skipped; the
    /// pass goes on.
    public func readBlocks(_ polls: [Poll]) async -> BlockReadResult {
        var result = BlockReadResult()
        let began = Date()
        for poll in polls {
            do {
                result.blocks[poll.key] = try await request(poll.request)
            } catch {
                result.errors[poll.key] = error.localizedDescription
            }
        }
        result.seconds = Date().timeIntervalSince(began)
        return result
    }

    /// Reads fault codes: service 03 (stored), 07 (pending) or 0A (permanent). Nothing
    /// else can be sent this way: service 04 is not on the read-only list.
    public func readCodes(service: UInt8) async throws -> [DTC] {
        let data = try await request([service])
        return DTCDecoder.decode(canReply: data)
    }

    /// Reads the VIN (service 09, PID 02).
    public func readVIN() async throws -> String {
        let data = try await request([0x09, 0x02])
        // data: PID echo, item count, then 17 ASCII characters.
        let printable = data.dropFirst(1).filter { $0 >= 0x20 && $0 < 0x7F }
        return String(decoding: printable.suffix(17), as: UTF8.self)
    }

    /// Reads the calibration ids (service 09, PID 04): 16 ASCII bytes each.
    public func readCalibrationIDs() async throws -> [String] {
        let data = try await request([0x09, 0x04])
        // data: PID echo, item count, then 16 bytes per id, padded with zeros.
        var ids: [String] = []
        var index = 2
        while index < data.count {
            let end = min(index + 16, data.count)
            let printable = data[index..<end].filter { $0 > 0x20 && $0 < 0x7F }
            if !printable.isEmpty {
                ids.append(String(decoding: printable, as: UTF8.self))
            }
            index = end
        }
        return ids
    }

    /// The adapter's own version string (`ATI`).
    public func adapterIdentity() async throws -> String {
        try await adapter("ATI").first ?? ""
    }

    /// Battery voltage as the adapter measures it at the OBD port (`ATRV`). Nothing is
    /// sent to the vehicle.
    public func adapterVoltage() async throws -> Double? {
        guard let line = try await adapter("ATRV").first else { return nil }
        return Double(line.uppercased().replacingOccurrences(of: "V", with: ""))
    }
}
