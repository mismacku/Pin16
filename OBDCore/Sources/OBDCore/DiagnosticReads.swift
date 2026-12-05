import Foundation

/// The diagnostics reads: readiness, the freeze frame and the monitor test results. Each
/// is a series of service 01, 02 and 06 requests, all through `request`, so the read-only
/// policy checks every one. Nothing here can clear or reset what it reads.
extension ELM327Session {

    /// Reads `01 01` (lamp, stored-code count, monitors), then the counters that go with
    /// it. A counter the truck does not answer is left out; only `01 01` must answer.
    public func readReadiness() async throws -> Readiness {
        let data = try await request([0x01, 0x01])
        guard let status = MonitorStatus.decode(data) else {
            throw OBDError.malformed("readiness reply too short")
        }
        var readiness = Readiness(status: status)
        readiness.kilometresWithLampOn = await optionalCounter(0x21, width: 2)
        readiness.kilometresSinceCleared = await optionalCounter(0x31, width: 2)
        readiness.warmUpsSinceCleared = await optionalCounter(0x30, width: 1)
        readiness.minutesSinceCleared = await optionalCounter(0x4E, width: 2)
        if let thisDrive = try? await request([0x01, 0x41]) {
            readiness.thisDrive = MonitorStatus.decode(thisDrive)
        }
        return readiness
    }

    /// Reads freeze frame 0: the code that stored it (`02 02 00`), the supported-PID
    /// bitmaps, then each listed PID this app can decode. Only PIDs the bitmaps list
    /// are asked for.
    public func readFreezeFrame() async throws -> FreezeFrame {
        let codeReply = try await request([0x02, 0x02, 0x00])
        guard let codeBytes = FreezeFrame.payload(codeReply, pid: 0x02) else {
            throw OBDError.noReply
        }
        guard let code = FreezeFrame.code(fromPID02: codeBytes) else {
            return FreezeFrame(code: nil)
        }

        var listed: [UInt8] = []
        for base: UInt8 in [0x00, 0x20, 0x40] {
            if base != 0 && !listed.contains(base) { break }
            let reply = try await request([0x02, base, 0x00])
            guard let bitmap = FreezeFrame.payload(reply, pid: base) else {
                throw OBDError.noReply
            }
            listed += SupportBitmap.ids(base: base, bytes: bitmap)
        }

        var frame = FreezeFrame(code: code)
        for pid in listed where pid != 0x02 && !SupportBitmap.isBitmapID(pid) {
            guard StandardPIDs.canDecode(pid) else {
                frame.undecoded.append(pid)
                continue
            }
            do {
                let reply = try await request([0x02, pid, 0x00])
                if let bytes = FreezeFrame.payload(reply, pid: pid),
                   let reading = StandardPIDs.reading(pid: pid, bytes: bytes) {
                    frame.readings.append(reading)
                } else {
                    frame.unanswered.append(pid)
                }
            } catch OBDError.notConnected {
                throw OBDError.notConnected
            } catch {
                frame.unanswered.append(pid)
            }
        }
        return frame
    }

    /// Reads the supported-monitor bitmaps (`06 00`, `06 20` … `06 A0`, each only if the
    /// one before lists it), then every listed monitor. An unlisted id would time out
    /// and hold up the gauges, so none is ever asked for. `progress` is told after the
    /// bitmaps and after each monitor.
    public func readMonitors(progress: @Sendable (MonitorScanProgress) -> Void) async throws -> MonitorScan {
        progress(MonitorScanProgress(done: 0, total: 0))
        var listed: [UInt8] = []
        for base: UInt8 in [0x00, 0x20, 0x40, 0x60, 0x80, 0xA0] {
            if base != 0 && !listed.contains(base) { break }
            try Task.checkCancellation()
            let reply = try await request([0x06, base])
            listed += SupportBitmap.ids(base: base, bytes: Array(reply.dropFirst()))
        }

        var scan = MonitorScan()
        scan.supported = listed.filter { !SupportBitmap.isBitmapID($0) }
        progress(MonitorScanProgress(done: 0, total: scan.supported.count))

        for (index, monitor) in scan.supported.enumerated() {
            try Task.checkCancellation()
            do {
                let reply = try await request([0x06, monitor])
                if let tests = MonitorTest.records(reply, monitor: monitor) {
                    scan.results.append(MonitorResult(monitorID: monitor, tests: tests))
                } else {
                    scan.failures[monitor] = "Unreadable reply: not whole test records"
                }
            } catch OBDError.notConnected {
                throw OBDError.notConnected
            } catch {
                scan.failures[monitor] = error.localizedDescription
            }
            progress(MonitorScanProgress(done: index + 1, total: scan.supported.count))
        }
        return scan
    }

    /// A service 01 counter, or nil if the truck does not answer it.
    private func optionalCounter(_ pid: UInt8, width: Int) async -> Int? {
        guard let data = try? await request([0x01, pid]) else { return nil }
        return Readiness.counter(data, pid: pid, width: width)
    }
}
