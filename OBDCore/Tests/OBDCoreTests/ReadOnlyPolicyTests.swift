import XCTest
@testable import OBDCore

final class ReadOnlyPolicyTests: XCTestCase {

    func testReadRequestsAreAllowed() throws {
        let allowed: [[UInt8]] = [
            [0x01, 0x0C], [0x02, 0x0C, 0x00], [0x03], [0x06, 0x21], [0x07],
            [0x09, 0x02], [0x0A], [0x1A, 0x81], [0x21, 0x01], [0x21, 0xAD],
        ]
        for request in allowed {
            XCTAssertNoThrow(try ReadOnlyPolicy.check(request: request), ReadOnlyPolicy.hex(request))
        }
    }

    func testTheListIsExactlyTheNineReadServices() {
        XCTAssertEqual(
            ReadOnlyPolicy.readServices,
            [0x01: 2, 0x02: 3, 0x03: 1, 0x06: 2, 0x07: 1, 0x09: 2, 0x0A: 1, 0x1A: 2, 0x21: 2]
        )
    }

    func testEveryOtherServiceIsRefused() {
        for service in UInt8.min...UInt8.max where ReadOnlyPolicy.readServices[service] == nil {
            for length in 1...4 {
                let request = [service] + [UInt8](repeating: 0x00, count: length - 1)
                XCTAssertThrowsError(try ReadOnlyPolicy.check(request: request), ReadOnlyPolicy.hex(request)) { error in
                    guard case OBDError.notReadOnly = error else {
                        return XCTFail("wrong error for \(ReadOnlyPolicy.hex(request)): \(error)")
                    }
                }
            }
        }
    }

    func testWritesClearsAndSessionChangesAreRefused() {
        let refused: [[UInt8]] = [
            [0x04],                         // clear stored codes
            [0x14, 0xFF, 0x00],             // clear diagnostic information
            [0x10, 0x02],                   // session control
            [0x11, 0x01],                   // ECU reset
            [0x27, 0x01],                   // security access
            [0x2E, 0xF1, 0x90, 0x00],       // write data by identifier
            [0x2F, 0x00, 0x00, 0x03],       // input/output control
            [0x30, 0x01, 0x00],             // KWP input/output control
            [0x31, 0x01, 0xFF, 0x00],       // routine control
            [0x34, 0x00], [0x36, 0x01], [0x37], // download, transfer, exit
            [0x3B, 0x01, 0x00],             // KWP write by local identifier
            [0x3D, 0x00],                   // write memory
            [0x3E, 0x00],                   // tester present
        ]
        for request in refused {
            XCTAssertThrowsError(try ReadOnlyPolicy.check(request: request), ReadOnlyPolicy.hex(request))
        }
    }

    /// Clearing codes is the one request that changes anything, and it is kept off the
    /// read-only list: one fixed byte that only `ELM327Session.clearCodes()` sends.
    func testTheClearRequestIsOneByteAndNotOnTheReadOnlyList() {
        XCTAssertEqual(ReadOnlyPolicy.clearCodesRequest, [0x04])
        XCTAssertNil(ReadOnlyPolicy.readServices[0x04])
        XCTAssertThrowsError(try ReadOnlyPolicy.check(request: ReadOnlyPolicy.clearCodesRequest)) { error in
            guard case OBDError.notReadOnly = error else {
                return XCTFail("wrong error: \(error)")
            }
        }
    }

    func testAReadServiceOfTheWrongLengthIsRefused() {
        let refused: [[UInt8]] = [
            [], [0x21], [0x21, 0x01, 0x00], [0x01], [0x01, 0x0C, 0x0D], [0x03, 0x00], [0x09],
        ]
        for request in refused {
            XCTAssertThrowsError(try ReadOnlyPolicy.check(request: request), ReadOnlyPolicy.hex(request))
        }
    }

    func testSetUpCommandsAreAllowed() {
        let allowed = [
            "ATZ", "ATI", "ATE0", "ATL0", "ATS0", "ATH1", "ATAT1", "ATRV", "ATDPN",
            "ATSP6", "ATSH7E0", "ATCRA7E8", "ATST32",
        ]
        for command in allowed {
            XCTAssertNoThrow(try ReadOnlyPolicy.check(adapterCommand: command), command)
        }
    }

    func testOtherAdapterCommandsAreRefused() {
        let refused = [
            "", "AT", "atz", "ATCAF0", "ATMA", "ATWM8100F13E", "ATPB0000", "ATBI", "ATFE",
            "ATSH", "ATSH7E", "ATSH7E0A", "ATSH7EG", "ATSP", "ATSP66", "ATCRA", "ATCRA7E8 ",
            "ATZ\r04", "2101",
        ]
        for command in refused {
            XCTAssertThrowsError(try ReadOnlyPolicy.check(adapterCommand: command), command)
        }
    }
}
