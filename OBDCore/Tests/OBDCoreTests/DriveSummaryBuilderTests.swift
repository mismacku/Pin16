import XCTest
@testable import OBDCore

final class DriveSummaryBuilderTests: XCTestCase {

    private var rules: Rules!

    override func setUpWithError() throws {
        rules = try Rules.bundled().addingStandardFields()
    }

    // MARK: Made-up recordings

    /// One made-up row: its time, the values put into the demo's captured replies, and
    /// raw bytes put over those, by block and byte index.
    private struct MadeRow {
        var t: Double
        var values: [String: Double]
        var bytes: [String: [Int: UInt8]] = [:]
    }

    /// A capture written by hand, each block the demo's captured reply with the given
    /// values and bytes put in. Fields not given keep the captured values.
    private func csv(_ rows: [MadeRow], blocks: [String] = ["2101", "2103", "2125", "2185", "2182", "0133"],
                     sidecar: Data? = nil) throws -> CaptureReading {
        var text = "time,elapsed_s," + blocks.joined(separator: ",") + "\n"
        for row in rows {
            var cells = ["2026-12-05T10:00:00.000000-07:00", String(format: "%.3f", row.t)]
            for key in blocks {
                let hex = DemoAdapter.block(key) ?? DemoAdapter.capturedPIDs[key] ?? ""
                guard var reply = DemoAdapter.bytes(fromHex: hex) else {
                    cells.append("ERR")
                    continue
                }
                for field in rules.fields where Poll(key: field.poll)?.key == key {
                    if let value = row.values[field.name] {
                        field.put(value, into: &reply)
                    }
                }
                for (index, byte) in row.bytes[key] ?? [:] where index < reply.count {
                    reply[index] = byte
                }
                cells.append(reply.map { String(format: "%02x", $0) }.joined())
            }
            text += cells.joined(separator: ",") + "\n"
        }
        return try CaptureReading(csv: text, sidecar: sidecar)
    }

    /// Rows every `step` seconds for `seconds`, with `values(t)` in each.
    private func rows(seconds: Double, step: Double, _ values: (Double) -> [String: Double],
                      bytes: (Double) -> [String: [Int: UInt8]] = { _ in [:] }) -> [MadeRow] {
        var out: [MadeRow] = []
        var index = 0
        while Double(index) * step < seconds - 1e-9 {
            let t = Double(index) * step
            out.append(MadeRow(t: t, values: values(t), bytes: bytes(t)))
            index += 1
        }
        return out
    }

    /// A cruise at a steady speed with the engine running: warm, closed loop.
    private func cruise(_ t: Double) -> [String: Double] {
        ["rpm": 2000, "speed": 80, "maf": 20, "iat": 20, "coolant": 90, "throttle": 25, "load": 35,
         "accel_pedal": 25, "trim_b1": 0, "trim_b2": 0, "short_trim_b1": 0, "short_trim_b2": 0,
         StandardFields.barometer.name: 81]
    }

    private func meta(pace: Poll?, timing: [CaptureTiming]? = nil) throws -> Data {
        let polls = [Poll(key: "2101")].compactMap { $0 }
        let run = CaptureRun(polls: polls, listName: "test", tx: 0x7E0, rx: 0x7E8, out: "test.csv", madeBy: "test")
        var meta = CaptureMeta(run: run, polls: polls, started: "2026-12-05T10:00:00.000000-07:00", pace: pace)
        meta.finished = "2026-12-05T10:10:00.000000-07:00"
        meta.timing = timing
        return try meta.encoded()
    }

    private static var demo: DriveSummary?

    /// The demo's loop, summarised once for the tests that only read it.
    private func demoSummary() throws -> DriveSummary {
        if let kept = Self.demo {
            return kept
        }
        let reading = try DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules)
        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "demo"))
        Self.demo = summary
        return summary
    }

    // MARK: The demo

    func testTheDeepestKnockRetardIsAPeak() throws {
        // A minute of cruise with the knock feedback at 0 but for two seconds at 30 s,
        // when it steps to 2.5 degrees of retard and back.
        let reading = try csv(rows(seconds: 60, step: 1) { (t: Double) -> [String: Double] in
            ["rpm": 2000, "speed": 60, "knock_feedback": (30...31).contains(t) ? -2.5 : 0]
        }, blocks: ["2101", "2103", "2125", "2185", "2182", "0133", "2137"])
        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "test"))
        let knock = try XCTUnwrap(summary.extremes.first { $0.field == "knock_feedback" })
        XCTAssertEqual(knock.title, "Knock feedback")
        XCTAssertEqual(knock.unit, "°")
        XCTAssertEqual(knock.lowest, -2.5)
        XCTAssertEqual(knock.lowestAt, 30)
        XCTAssertEqual(knock.highest, 0)
        XCTAssertFalse(knock.isEstimate)
        // The card shows each value's highest, which for the knock feedback is always 0,
        // so it leaves it to the report page.
        XCTAssertFalse(DriveSummaryCardRows(summary: summary).peaks.contains { $0.id == "knock_feedback" })
        XCTAssertTrue(DriveSummaryCardRows(summary: summary).peaks.contains { $0.id == "rpm" })

        // A recording without the knock block has no such peak.
        let without = try csv(rows(seconds: 10, step: 1) { (_: Double) -> [String: Double] in ["rpm": 2000] })
        XCTAssertNil(DriveSummary.make(reading: without, rules: rules, inputs: .init(name: "test")).extremes.first { $0.field == "knock_feedback" })
    }

    func testTheDemosOnePullIsFound() throws {
        let summary = try demoSummary()
        XCTAssertEqual(summary.pulls.count, 1)
        let pull = try XCTUnwrap(summary.pulls.first)
        XCTAssertEqual(pull.start, DemoDrive.pullStart, accuracy: 0.5)
        XCTAssertEqual(pull.mphStart ?? 0, 45, accuracy: 1)
        XCTAssertEqual(pull.mphEnd ?? 0, 83, accuracy: 1.5)
        XCTAssertGreaterThan(pull.peakBoostPsi ?? 0, 5)
        XCTAssertEqual(pull.shifts, 1)
        XCTAssertFalse(pull.isCoarse)
    }

    func testTheDemosRecordingIsDescribed() throws {
        let summary = try demoSummary()
        XCTAssertEqual(summary.name, "demo")
        XCTAssertEqual(summary.madeBy, "Pin16 demo")
        XCTAssertNotNil(summary.started)
        XCTAssertTrue(summary.finishedCleanly)
        XCTAssertTrue(summary.paced)
        XCTAssertEqual(summary.blocks.first, "2101")
        XCTAssertGreaterThan(summary.rowsPerSecond, 5)
    }

    func testTheDemosMilesAndSecondsAddUp() throws {
        let summary = try demoSummary()
        let moving = try XCTUnwrap(summary.movingSeconds)
        let idle = try XCTUnwrap(summary.idleSeconds)
        let off = try XCTUnwrap(summary.engineOffSeconds)
        XCTAssertEqual(moving + idle + off, summary.seconds, accuracy: 0.2)
        XCTAssertEqual(idle, 0)
        XCTAssertEqual(off, 0)
        // Between 45 and 83 mph for 40 seconds.
        let miles = try XCTUnwrap(summary.miles)
        XCTAssertGreaterThan(miles, 45 * 40 / 3600)
        XCTAssertLessThan(miles, 83 * 40 / 3600)
        XCTAssertEqual(summary.topMph ?? 0, 83, accuracy: 1)
        XCTAssertEqual(summary.movingMph ?? 0, miles / (moving / 3600), accuracy: 1)
    }

    func testTheDemosExtremesAreInOrderAndInTheScreensWords() throws {
        let summary = try demoSummary()
        let fields = summary.extremes.map(\.field)
        XCTAssertEqual(Array(fields.prefix(6)), ["rpm", "speed", "boost", "coolant", "iat", "atf_temp"])
        let boost = try XCTUnwrap(summary.extremes.first { $0.field == "boost" })
        XCTAssertEqual(boost.title, "Boost")
        XCTAssertEqual(boost.unit, "psi")
        XCTAssertTrue(boost.isEstimate)
        let coolant = try XCTUnwrap(summary.extremes.first { $0.field == "coolant" })
        XCTAssertEqual(coolant.unit, "°F")
        XCTAssertEqual(coolant.highest, 203, accuracy: 1)
        XCTAssertEqual(summary.extremes.first?.title, "Engine speed")
        // The pull's peak and the drive's agree.
        XCTAssertEqual(boost.highest, summary.pulls.first?.peakBoostPsi ?? 0, accuracy: 0.3)
    }

    func testTheDemosGearsAndLockUp() throws {
        let summary = try demoSummary()
        XCTAssertFalse(summary.gears.isEmpty)
        XCTAssertEqual(summary.gears.map(\.gear), summary.gears.map(\.gear).sorted())
        XCTAssertEqual(summary.gears.reduce(0) { $0 + $1.seconds }, summary.seconds, accuracy: 0.5)
        let locked = try XCTUnwrap(summary.lockupSeconds)
        XCTAssertGreaterThan(locked, 0)
        XCTAssertLessThan(locked, summary.seconds)
    }

    func testTheDemosTrimsAreThoseOfItsMap() throws {
        let reading = try DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules)
        let map = TrimMap(reading: reading, rules: rules)
        let summary = try demoSummary()
        XCTAssertEqual(summary.trims.count, 4)
        let first = try XCTUnwrap(summary.trims.first)
        XCTAssertEqual(first.bank, 1)
        XCTAssertEqual(first.kind, .long)
        let expected = try XCTUnwrap(map.overall(bank: .one, kind: .long))
        XCTAssertEqual(first.percent, expected.percent, accuracy: 0.05)
        XCTAssertEqual(first.seconds, expected.seconds, accuracy: 0.05)
        XCTAssertTrue(summary.trimsOutOfRange.isEmpty)
    }

    func testTheDemosFreshReadsFollowItsPace() throws {
        let reading = try DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules)
        let reads = FreshReads.count(reading, rules: rules)
        // The lead block is fresh in every row, the others less often.
        XCTAssertEqual(reads["2101"], reading.rows.count)
        let quick = try XCTUnwrap(reads["2103"])
        let rest = try XCTUnwrap(reads["2104"])
        XCTAssertLessThan(quick, reading.rows.count)
        XCTAssertLessThan(rest, quick)
        XCTAssertGreaterThan(rest, 1)
    }

    func testTheSummarySurvivesItsFile() throws {
        let summary = try demoSummary()
        let back = try DriveSummary(data: try summary.encoded())
        XCTAssertEqual(back, summary)
    }

    // MARK: Fuel

    func testFuelMatchesTheTripComputerFedTheSameRows() throws {
        let reading = try DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules)
        let correction = 1.04
        var trip = TripComputer(started: Date(timeIntervalSinceReferenceDate: 0))
        for row in reading.rows {
            let values = rules.decode(row.replies)
            guard let speed = values["speed"] else { continue }
            let grams = FuelEconomy.gramsPerSecond(from: values, correction: correction)
            trip.add(TripComputer.Sample(
                time: Date(timeIntervalSinceReferenceDate: row.elapsed),
                speedKmh: speed,
                gallonsPerHour: grams.map { FuelEconomy.gallonsPerHour(gramsPerSecond: $0) },
                engineRunning: (values["rpm"] ?? 0) >= FuelEconomy.runningRPM
            ))
        }
        let summary = DriveSummary.make(reading: reading, rules: rules,
                                        inputs: .init(name: "demo", fuelCorrection: correction))
        XCTAssertGreaterThan(trip.gallons, 0)
        XCTAssertEqual(summary.gallons ?? 0, trip.gallons, accuracy: 0.005)
        XCTAssertEqual(summary.mpg ?? 0, trip.averageMPG ?? -1, accuracy: 0.05)
        XCTAssertEqual(summary.fuelCorrection, correction)
    }

    func testAnEngineOffStretchCountsNoFuel() throws {
        // Key on, engine off: the airflow meter still reads a little.
        let made = rows(seconds: 60, step: 0.15) { _ in
            ["rpm": 0, "speed": 0, "maf": 3, "iat": 20, "coolant": 40, "throttle": 18, "accel_pedal": 15.7,
             StandardFields.barometer.name: 81]
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "parked"))
        XCTAssertEqual(summary.gallons, 0)
        XCTAssertNil(summary.mpg)
        XCTAssertEqual(summary.miles, 0)
        XCTAssertEqual(summary.engineOffSeconds ?? 0, summary.seconds, accuracy: 0.05)
        XCTAssertEqual(summary.movingSeconds, 0)
        XCTAssertEqual(summary.idleSeconds, 0)
        XCTAssertNil(summary.movingMph)
        // The commanded gear reads with the engine stopped, but counts for nothing.
        XCTAssertTrue(summary.gears.isEmpty)
        // No boost is worked out with the engine stopped.
        XCTAssertNil(summary.extremes.first { $0.field == "boost" })
    }

    func testStoppedTimeIsIdleWithTheEngineRunningAndOffWithout() throws {
        // Ten seconds moving, ten idling, ten with the engine off.
        let made = rows(seconds: 30, step: 0.5) { t in
            var values = self.cruise(t)
            if t >= 10 {
                values["speed"] = 0
            }
            if t >= 20 {
                values["rpm"] = 0
            }
            return values
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "mixed"))
        XCTAssertEqual(summary.movingSeconds ?? 0, 10, accuracy: 0.6)
        XCTAssertEqual(summary.idleSeconds ?? 0, 10, accuracy: 0.6)
        XCTAssertEqual(summary.engineOffSeconds ?? 0, 9.5, accuracy: 0.6)
        XCTAssertEqual((summary.movingSeconds ?? 0) + (summary.idleSeconds ?? 0) + (summary.engineOffSeconds ?? 0),
                       summary.seconds, accuracy: 0.2)
    }

    func testAPausedRecordingAddsNoDistanceAcrossTheGap() throws {
        // 80 km/h for ten seconds, a minute's gap, ten seconds more.
        var made = rows(seconds: 10, step: 0.5, cruise)
        made += rows(seconds: 10, step: 0.5, cruise).map { MadeRow(t: $0.t + 70, values: $0.values) }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "paused"))
        // About 20 seconds at 80 km/h, and at most one capped step across the gap.
        let expected = 80 / FuelEconomy.kilometresPerMile * 21 / 3600
        XCTAssertEqual(summary.miles ?? 0, expected, accuracy: 0.01)
        XCTAssertEqual(summary.movingMph ?? 0, 80 / FuelEconomy.kilometresPerMile, accuracy: 1)
    }

    // MARK: Boost

    func testABlipOfThePedalDoesNotSetPeakBoost() throws {
        // A short stab at 900 rpm: the throttle snaps open and airflow leaps for two rows
        // as air rushes in, then the pedal comes back up before any pull.
        let made = rows(seconds: 8, step: 0.15) { t in
            let open = t >= 2 && t < 2.6
            let rushing = t >= 2 && t < 2.3
            return ["rpm": 900, "speed": 0, "maf": rushing ? 60 : 8, "iat": 20, "coolant": 90,
                    "throttle": open ? 80 : 18, "accel_pedal": open ? 60 : 15.7,
                    StandardFields.barometer.name: 81]
        }
        let reading = try csv(made)
        // The rush on its own would read far above the barometer.
        let rush = try XCTUnwrap(BoostEstimate.boost(from: ["maf": 60, "iat": 20, "rpm": 900, "baro": 81]))
        XCTAssertGreaterThan(rush, 50)

        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "blip"))
        XCTAssertTrue(summary.pulls.isEmpty)
        let boost = try XCTUnwrap(summary.extremes.first { $0.field == "boost" })
        XCTAssertLessThan(boost.highest, 0)
        let trace = try XCTUnwrap(summary.traces.first { $0.field == "boost" })
        XCTAssertLessThan(trace.values.compactMap { $0 }.max() ?? 1, 0)
    }

    // MARK: Fuel trims

    func testATrimWellAwayFromZeroIsFoundOnTheMap() throws {
        // Half a minute at 2,200 rpm and 35% load with bank 1 adding 14%, then a minute
        // elsewhere with both banks near zero.
        let made = rows(seconds: 90, step: 0.5) { t in
            var values = self.cruise(t)
            if t < 30 {
                values["rpm"] = 2200
                values["trim_b1"] = 14
            } else {
                values["rpm"] = 3200
                values["load"] = 55
                values["trim_b1"] = 1.5
                values["trim_b2"] = -1.5
            }
            return values
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "lean"))
        XCTAssertEqual(summary.trimsOutOfRange.count, 1)
        let place = try XCTUnwrap(summary.trimsOutOfRange.first)
        XCTAssertEqual(place.bank, 1)
        XCTAssertEqual(place.kind, .long)
        XCTAssertEqual(place.percent, 14, accuracy: 0.5)
        XCTAssertEqual(place.seconds, 30, accuracy: 1)
        XCTAssertEqual(place.rpm, "2,000–2,500 rpm")
        XCTAssertEqual(place.load, "30–40% load")
        let overall = try XCTUnwrap(summary.trims.first { $0.bank == 1 && $0.kind == .long })
        XCTAssertGreaterThan(overall.percent, 3)
    }

    func testAShortStretchOfBadTrimIsNotListed() throws {
        let made = rows(seconds: 60, step: 0.5) { t in
            var values = self.cruise(t)
            values["trim_b2"] = t < 4 ? -20 : 0
            return values
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "brief"))
        XCTAssertTrue(summary.trimsOutOfRange.isEmpty)
    }

    // MARK: Switches

    func testABitThatTurnsOnAndOffIsReported() throws {
        // Bit 0x10 of 2125's byte 2 on from 20 s to 50 s; byte 7 a number running through
        // every value; byte 5's lowest bit flickering every row.
        let made = rows(seconds: 80, step: 0.5, cruise) { t in
            let step = Int((t / 0.5).rounded())
            return ["2125": [
                2: t >= 20 && t < 50 ? 0x10 : 0x00,
                7: UInt8(step % 256),
                5: UInt8(step % 2),
            ]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "switch"))
        let found = summary.switches.filter { $0.block == "2125" }
        XCTAssertEqual(found.count, 1)
        let bit = try XCTUnwrap(found.first)
        XCTAssertEqual(bit.byte, 2)
        XCTAssertEqual(bit.mask, 0x10)
        XCTAssertFalse(bit.onAtStart)
        XCTAssertEqual(bit.changes, 2)
        XCTAssertEqual(bit.firstChangeAt, 20, accuracy: 0.01)
        XCTAssertEqual(bit.secondsOn, 30, accuracy: 0.01)
        // A whole pass to a row: every row read the block.
        XCTAssertEqual(bit.reads, made.count)
        XCTAssertEqual(DriveSummaryFormat.place(of: bit), "2125 byte 2 bit 0x10")
    }

    func testFlagsThatShareAByteAreAllFound() throws {
        // Three flags in one byte, each with its own times, so the byte takes six values:
        // more than a rule that counted values would allow, and how a real byte of flags
        // behaves. Beside it a lever's byte, one contact to a position.
        let made = rows(seconds: 120, step: 0.5, cruise) { t in
            var flags: UInt8 = 0
            if t >= 10 && t < 100 { flags |= 0x01 }
            if t >= 30 && t < 60 { flags |= 0x02 }
            if t >= 40 && t < 110 { flags |= 0x40 }
            let lever: UInt8 = t < 20 ? 0x80 : (t < 25 ? 0x40 : (t < 30 ? 0x20 : 0x10))
            return ["2125": [2: flags, 3: lever]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "flags"))
        let flags = summary.switches.filter { $0.block == "2125" && $0.byte == 2 }
        XCTAssertEqual(flags.map(\.mask), [0x01, 0x02, 0x40])
        XCTAssertEqual(flags.map(\.changes), [2, 2, 2])
        XCTAssertEqual(flags.map(\.secondsOn), [90, 30, 70])
        let lever = summary.switches.filter { $0.block == "2125" && $0.byte == 3 }
        XCTAssertEqual(lever.map(\.mask), [0x10, 0x20, 0x40, 0x80])
    }

    func testBitsTheRulesNameAreLeftOutAndTheirNeighboursAreNot() throws {
        // The rules name two bits of 2125's byte 6 (four-wheel drive and low range). A
        // third bit of that byte is nobody's yet, and is the only one listed.
        let made = rows(seconds: 90, step: 0.5, cruise) { t in
            var flags: UInt8 = 0
            if t >= 10 && t < 80 { flags |= 0x20 }
            if t >= 40 && t < 60 { flags |= 0x08 }
            if t >= 20 && t < 30 { flags |= 0x01 }
            return ["2125": [6: flags]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "named"))
        let found = summary.switches.filter { $0.block == "2125" && $0.byte == 6 }
        XCTAssertEqual(found.map(\.mask), [0x01])
        // The lever's byte is read whole by the rules, as the shift range.
        XCTAssertTrue(summary.switches.filter { $0.block == "2125" && $0.byte == 4 }.isEmpty)
        XCTAssertEqual(DriveSummarySwitches.readBits(of: rules)["2125"]?[6], 0x28)
        XCTAssertEqual(DriveSummarySwitches.readBits(of: rules)["2125"]?[4], 0xFF)
    }

    func testABytesNumbersAreNotSwitches() throws {
        // Coolant warming one count at a time, which no rule should take for switches.
        let made = rows(seconds: 60, step: 0.5) { t in
            var values = self.cruise(t)
            values["coolant"] = 60 + (t / 6).rounded(.down)
            return values
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules, inputs: .init(name: "warming"))
        XCTAssertTrue(summary.switches.isEmpty)
        XCTAssertTrue(DriveSummarySwitches.hasCountingRun([0x63, 0x64, 0x65]))
        XCTAssertTrue(DriveSummarySwitches.hasCountingRun([0x10, 0x63, 0x64, 0x65, 0x80]))
        XCTAssertFalse(DriveSummarySwitches.hasCountingRun([0x01, 0x02, 0x04]))
        XCTAssertFalse(DriveSummarySwitches.hasCountingRun([0xFE, 0xFF]))
    }

    func testANumberNoRuleReadsIsNotTakenForFlags() throws {
        // A byte nothing reads, drifting up and down by one count over four values. Its
        // two low bits change, as two flags would, but it carries: 1 to 2 changes both.
        let drift: [UInt8] = [0, 1, 2, 3, 2, 1, 0, 1, 2, 3]
        let made = rows(seconds: 100, step: 0.5, cruise) { t in
            ["2125": [2: drift[Int(t / 10) % drift.count]]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "drift"))
        XCTAssertTrue(summary.switches.filter { $0.block == "2125" }.isEmpty)

        // The same four values from two flags changing one at a time are flags.
        let flags: [UInt8] = [0, 1, 3, 2, 0, 2, 3, 1, 0, 1]
        let other = rows(seconds: 100, step: 0.5, cruise) { t in
            ["2125": [2: flags[Int(t / 10) % flags.count]]]
        }
        let second = DriveSummary.make(reading: try csv(other, sidecar: try meta(pace: nil)), rules: rules,
                                       inputs: .init(name: "two flags"))
        XCTAssertEqual(second.switches.filter { $0.block == "2125" }.map(\.mask), [0x01, 0x02])
    }

    func testABitThatFlickersOnMostReadsIsNotASwitch() throws {
        // On for every third read: it changes on two reads in three.
        let made = rows(seconds: 60, step: 0.5, cruise) { t in
            let step = Int((t / 0.5).rounded())
            return ["2125": [2: step % 3 == 0 ? 0x10 : 0x00]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "flicker"))
        XCTAssertTrue(summary.switches.filter { $0.block == "2125" }.isEmpty)
    }

    // MARK: Drive modes

    func testTimeInEachDriveModeIsAddedUp() throws {
        // 2WD for 20 s, 4H for 30 s, 4L for 25 s, then 4H to the end.
        let made = rows(seconds: 90, step: 0.5, cruise) { t in
            var flags: UInt8 = 0
            if t >= 20 { flags |= 0x20 }
            if t >= 50 && t < 75 { flags |= 0x08 }
            return ["2125": [6: flags]]
        }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "modes"))
        let modes = try XCTUnwrap(summary.driveModes)
        XCTAssertEqual(modes.map(\.mode), [.twoWheel, .fourHigh, .fourLow])
        XCTAssertEqual(modes[0].seconds, 20, accuracy: 0.51)
        XCTAssertEqual(modes[2].seconds, 25, accuracy: 0.51)
        XCTAssertEqual(modes.reduce(0) { $0 + $1.seconds }, summary.seconds, accuracy: 0.01)
    }

    func testADriveThatNeverLeftTwoWheelDriveSaysOnlyThat() throws {
        let made = rows(seconds: 30, step: 0.5, cruise) { _ in ["2125": [6: 0x04]] }
        let summary = DriveSummary.make(reading: try csv(made, sidecar: try meta(pace: nil)), rules: rules,
                                        inputs: .init(name: "two wheel"))
        XCTAssertEqual(summary.driveModes?.map(\.mode), [.twoWheel])
        XCTAssertTrue(DriveSummaryCardRows(summary: summary).notes.allSatisfy { $0.id != "drive" })
    }

    // MARK: Traces

    func testTracesHaveEvenStepsAndAFewHundredValuesAtMost() throws {
        let summary = try demoSummary()
        XCTAssertEqual(summary.traces.map(\.field), ["speed", "rpm", "boost", "iat", "atf_temp"])
        for trace in summary.traces {
            XCTAssertEqual(trace.step, 1)
            XCTAssertEqual(trace.values.count, Int(summary.seconds) + 1)
        }
        let speed = try XCTUnwrap(summary.traces.first)
        XCTAssertEqual(speed.unit, "mph")
        XCTAssertEqual(speed.title, "Speed")
        let firstSpeed: Double? = speed.values.first ?? nil
        XCTAssertEqual(firstSpeed ?? 0, 45, accuracy: 1)

        let long = rows(seconds: 1200, step: 1, cruise)
        let longSummary = DriveSummary.make(reading: try csv(long), rules: rules, inputs: .init(name: "long"))
        let trace = try XCTUnwrap(longSummary.traces.first)
        XCTAssertEqual(trace.values.count, DriveSummaryTraces.maxValues)
        XCTAssertEqual(trace.step, longSummary.seconds / Double(DriveSummaryTraces.maxValues - 1), accuracy: 0.01)
        XCTAssertTrue(trace.values.allSatisfy { $0 != nil })
    }

    func testATraceIsEmptyWhereNothingWasRead() {
        let values = DriveSummaryTraces.values(times: [0, 1, 2, 10], values: [1, 2, 3, 4], step: 1, count: 11, decimals: 0)
        XCTAssertEqual(values.count, 11)
        XCTAssertEqual(values[0], 1)
        XCTAssertNil(values[5])
        XCTAssertEqual(values[10], 4)
    }

    // MARK: What a recording may lack

    func testARecordingWithNoSidecarGPSOrGearStillSummarises() throws {
        let made = rows(seconds: 20, step: 0.5, cruise)
        let reading = try csv(made, blocks: ["2101"])
        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "bare"))
        XCTAssertNil(summary.started)
        XCTAssertNil(summary.madeBy)
        XCTAssertTrue(summary.finishedCleanly)
        XCTAssertFalse(summary.paced)
        XCTAssertNil(summary.gpsMiles)
        XCTAssertNil(summary.speedOverGPS)
        XCTAssertTrue(summary.gears.isEmpty)
        XCTAssertNil(summary.lockupSeconds)
        XCTAssertNil(summary.timing)
        XCTAssertNotNil(summary.miles)
        // No barometer: boost cannot be worked out.
        XCTAssertNil(summary.extremes.first { $0.field == "boost" })
        XCTAssertNoThrow(try summary.encoded())
    }

    func testAnEmptyRecordingSummarises() throws {
        let reading = try CaptureReading(csv: "time,elapsed_s,2101\n")
        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "empty"))
        XCTAssertEqual(summary.rows, 0)
        XCTAssertNil(summary.miles)
        XCTAssertTrue(summary.traces.isEmpty)
    }

    func testMarksAndThePedalComeFromTheInputs() throws {
        let reading = try csv(rows(seconds: 5, step: 0.5, cruise))
        let pedal = PedalRange(released: 16, floored: 80)
        let marks = [DriveMark(elapsed: 1.24, source: .phone), DriveMark(elapsed: 3.5, source: .watch)]
        let summary = DriveSummary.make(reading: reading, rules: rules,
                                        inputs: .init(name: "marked", marks: marks, pedal: pedal))
        XCTAssertEqual(summary.marks, [1.2, 3.5])
        XCTAssertEqual(summary.pedalReleased, 16)
        XCTAssertEqual(summary.pedalFloored, 80)
    }

    // MARK: GPS

    func testGPSDistanceLeavesOutAParkedPhonesWander() {
        var track: [RecordedFix] = []
        // A minute parked, wandering a few metres either way.
        for second in 0..<60 {
            let wobble = Double(second % 3 - 1) * 0.0001
            track.append(RecordedFix(elapsed: Double(second), latitude: 10 + wobble, longitude: 20, speed: 0))
        }
        // Then a minute north at 20 m/s.
        let metresPerDegree = TrackMath.earthRadius * Double.pi / 180
        for second in 0...60 {
            track.append(RecordedFix(elapsed: 60 + Double(second),
                                     latitude: 10 + Double(second) * 20 / metresPerDegree, longitude: 20, speed: 20))
        }
        let miles = DriveSummaryGPS.miles(track) ?? 0
        XCTAssertEqual(miles, 1200 / 1609.344, accuracy: 0.01)
        XCTAssertNil(DriveSummaryGPS.miles([]))
    }

    func testTheTrucksSpeedIsCheckedAgainstGPS() throws {
        // The truck reads 5% under GPS's 20 m/s.
        let truckKmh = 20 * 3.6 * 0.95
        let made = rows(seconds: 60, step: 0.25) { t in
            var values = self.cruise(t)
            values["speed"] = truckKmh
            return values
        }
        let track = (0..<60).map { second in
            RecordedFix(elapsed: Double(second), latitude: 10, longitude: 20, speed: 20)
        }
        let summary = DriveSummary.make(reading: try csv(made), rules: rules,
                                        inputs: .init(name: "checked", track: track))
        // The truck reads whole km/h, so 68.4 is read as 68.
        XCTAssertEqual(summary.speedOverGPS ?? 0, 68 / 3.6 / 20, accuracy: 0.002)
        XCTAssertEqual(DriveSummaryFormat.speedCheck(summary.speedOverGPS), "reads 6% low")

        // Too slow to check against.
        let slow = track.map { RecordedFix(elapsed: $0.elapsed, latitude: 10, longitude: 20, speed: 2) }
        let unchecked = DriveSummary.make(reading: try csv(made), rules: rules,
                                          inputs: .init(name: "slow", track: slow))
        XCTAssertNil(unchecked.speedOverGPS)
    }

    // MARK: Timing

    func testASlowHalfMinuteIsAStretchOfItsOwn() throws {
        func half(_ index: Int, reads: Int, slow: Int, adapter: Double) -> CaptureTiming {
            CaptureTiming(from: Double(index) * 30, seconds: 30, reads: reads, slow: slow, adapter: adapter,
                          paused: 1, front: reads)
        }
        // The last entry is all slow reads, but too short to judge.
        let entries = [
            half(0, reads: 420, slow: 2, adapter: 27), half(1, reads: 400, slow: 40, adapter: 27),
            half(2, reads: 90, slow: 60, adapter: 28.5), half(3, reads: 100, slow: 15, adapter: 28.4),
            half(4, reads: 410, slow: 0, adapter: 27),
            CaptureTiming(from: 150, seconds: 2, reads: 3, slow: 3, adapter: 1, paused: 0, front: 3),
        ]
        let timing = try XCTUnwrap(DriveSummary.timing(entries))
        XCTAssertEqual(timing.readsPerSecond, 1423.0 / 152, accuracy: 0.05)
        XCTAssertEqual(timing.slowStretches.map(\.from), [60, 90])
        XCTAssertEqual(timing.slowSeconds, 60)
        let first = try XCTUnwrap(timing.slowStretches.first)
        XCTAssertEqual(first.readsPerSecond, 3)
        XCTAssertEqual(first.adapterSeconds, 28.5)
        XCTAssertEqual(first.pausedSeconds, 1)
        XCTAssertEqual(first.appSeconds, 0.5)
        XCTAssertNil(DriveSummary.timing(nil))
        XCTAssertNil(DriveSummary.timing([]))
    }

    func testARecordingThatIsMostlySlowStillHasItsSlowStretchesCounted() throws {
        // Slow is judged by a stretch's own reads, so it does not matter that most of
        // the recording is slow.
        func half(_ index: Int, reads: Int, slow: Int) -> CaptureTiming {
            CaptureTiming(from: Double(index) * 30, seconds: 30, reads: reads, slow: slow, adapter: 29,
                          paused: 0, front: reads)
        }
        let entries = [
            half(0, reads: 190, slow: 55), half(1, reads: 170, slow: 60), half(2, reads: 395, slow: 1),
            half(3, reads: 200, slow: 65), half(4, reads: 180, slow: 70),
        ]
        let timing = try XCTUnwrap(DriveSummary.timing(entries))
        XCTAssertEqual(timing.slowStretches.map(\.from), [0, 30, 90, 120])
        XCTAssertEqual(timing.slowSeconds, 120)
    }

    func testTimingComesFromTheSidecar() throws {
        let entries = [CaptureTiming(from: 0, seconds: 10, reads: 140, slow: 0, adapter: 9, paused: 0, front: 140)]
        let reading = try csv(rows(seconds: 10, step: 0.5, cruise), sidecar: try meta(pace: nil, timing: entries))
        let summary = DriveSummary.make(reading: reading, rules: rules, inputs: .init(name: "timed"))
        XCTAssertEqual(summary.timing?.readsPerSecond, 14)
        XCTAssertEqual(summary.timing?.slowStretches, [])
        XCTAssertEqual(summary.madeBy, "test")
        XCTAssertFalse(summary.paced)
    }
}
