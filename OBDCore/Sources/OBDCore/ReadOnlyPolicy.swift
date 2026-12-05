import Foundation

/// The lock on what this app may send.
///
/// This app reads. It never flashes, erases or writes anything on an ECU, and the one
/// thing it can change is spelled out below: clearing the fault codes when the owner
/// asks (`clearCodesRequest`). Every other byte that leaves the phone for the adapter
/// passes one of the two checks below (`ELM327Session` is the only caller of the
/// transport), and both are allowlists: a blocklist only stops the write services
/// somebody remembered.
///
/// Adding a line to `readServices` is a decision that the request can only read.
public enum ReadOnlyPolicy {

    /// The one request that changes something on the ECU, added at the owner's request
    /// on 2026-12-05: service 04, a single byte with nothing after it. It clears the
    /// stored and pending fault codes, the freeze frame, and the results and readiness
    /// of the on-board monitors, and puts the check-engine lamp out.
    ///
    /// It is deliberately not on `readServices`, and `check(request:)` refuses it like
    /// any other write. Only `ELM327Session.clearCodes()` sends it, always exactly these
    /// bytes, and the app calls that from one place: the confirmation on the Codes tab.
    public static let clearCodesRequest: [UInt8] = [0x04]

    /// Service byte -> the request's exact length in bytes.
    public static let readServices: [UInt8: Int] = [
        0x01: 2, // OBD current data
        0x02: 3, // OBD freeze frame
        0x03: 1, // stored fault codes
        0x06: 2, // Toyota data records
        0x07: 1, // pending fault codes
        0x09: 2, // OBD vehicle information
        0x0A: 1, // permanent fault codes
        0x1A: 2, // KWP ECU identification
        0x21: 2, // KWP read by local identifier
    ]

    /// Refuses any ECU request that is not on the read-only list.
    public static func check(request: [UInt8]) throws {
        guard let service = request.first else {
            throw OBDError.notReadOnly("Refusing an empty request: only read-only requests can be sent")
        }
        guard let length = readServices[service] else {
            throw OBDError.notReadOnly(
                "Refusing \(hex(request)): service \(hex([service])) is not on the read-only list (01 02 03 06 07 09 0A 1A 21)")
        }
        guard request.count == length else {
            throw OBDError.notReadOnly(
                "Refusing \(hex(request)): a read-only \(hex([service])) request is \(length) byte(s), not \(request.count)")
        }
    }

    /// Adapter set-up commands with no argument. These configure the adapter itself;
    /// none of them puts a frame on the vehicle bus.
    public static let fixedAdapterCommands: Set<String> = [
        "ATZ",   // reset the adapter
        "ATI",   // adapter version
        "ATE0",  // echo off
        "ATL0",  // linefeeds off
        "ATS0",  // spaces off
        "ATH1",  // show CAN headers
        "ATAT1", // adaptive timing, default mode
        "ATRV",  // read battery voltage at the OBD port
        "ATDPN", // describe the protocol by number
    ]

    /// Adapter commands that take a hex argument: prefix -> number of hex digits.
    public static let adapterCommandsWithArgument: [String: Int] = [
        "ATSP": 1,  // set protocol (6 = ISO 15765-4 CAN, 11-bit, 500 kbaud)
        "ATSH": 3,  // set the 11-bit request header
        "ATCRA": 3, // receive only this 11-bit id
        "ATST": 2,  // response timeout, 4 ms units
    ]

    /// Refuses any adapter command that is not on the set-up list.
    ///
    /// The list matters as much as the service list: commands such as `ATCAF0` (raw CAN
    /// frames), `ATWM` (periodic wake-up messages) or `ATPB` would let bytes reach the bus
    /// that the service check never sees, so they are not here.
    public static func check(adapterCommand command: String) throws {
        if fixedAdapterCommands.contains(command) { return }
        for (prefix, digits) in adapterCommandsWithArgument where command.hasPrefix(prefix) {
            let argument = command.dropFirst(prefix.count)
            if argument.count == digits && argument.allSatisfy(isUppercaseHexDigit) { return }
        }
        throw OBDError.notReadOnly("Refusing adapter command \(command): it is not on the set-up list")
    }

    static func isUppercaseHexDigit(_ c: Character) -> Bool {
        (c >= "0" && c <= "9") || (c >= "A" && c <= "F")
    }

    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
