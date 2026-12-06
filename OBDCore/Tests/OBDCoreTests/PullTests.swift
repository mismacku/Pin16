import XCTest
@testable import OBDCore

final class PullTests: XCTestCase {

    private var rules: Rules!

    override func setUpWithError() throws {
        rules = try Rules.bundled().addingStandardFields()
    }

    // MARK: Made-up recordings

    /// A small capture written by hand: one row for each entry, each block the demo's
    /// captured reply with the given values put in, or `ERR` where a block is left out
    /// of that row. Fields not given keep the captured values.
    private func csv(
        _ rows: [(t: Double, values: [String: Double])],
        blocks: [String] = ["2101", "2103", "2104", "2185", "2182", "0133"],
        missing: [Int: Set<String>] = [:]
    ) throws -> CaptureReading {
        var text = "time,elapsed_s," + blocks.joined(separator: ",") + "\n"
        for (index, row) in rows.enumerated() {
            var cells = ["2026-12-05T10:00:00.000000-07:00", String(format: "%.3f", row.t)]
            for key in blocks {
                if missing[index]?.contains(key) == true {
                    cells.append("ERR")
                    continue
                }
                let hex = DemoAdapter.capturedBlocks[key] ?? DemoAdapter.capturedPIDs[key] ?? ""
                guard var reply = DemoAdapter.bytes(fromHex: hex) else {
                    cells.append("ERR")
                    continue
                }
                for field in rules.fields where Poll(key: field.poll)?.key == key {
                    if let value = row.values[field.name] {
                        field.put(value, into: &reply)
                    }
                }
                cells.append(reply.map { String(format: "%02x", $0) }.joined())
            }
            text += cells.joined(separator: ",") + "\n"
        }
        return try CaptureReading(csv: text)
    }

    /// Rows every `step` seconds for `seconds`, the pedal at `pedal(t)` and engine speed
    /// at `rpm(t)`.
    private func rows(seconds: Double, step: Double, pedal: (Double) -> Double,
                      rpm: @escaping (Double) -> Double = { _ in 3000 },
                      extra: (Double) -> [String: Double] = { _ in [:] }) -> [(t: Double, values: [String: Double])] {
        var out: [(t: Double, values: [String: Double])] = []
        var t = 0.0
        while t < seconds - 1e-9 {
            var values = ["accel_pedal": pedal(t), "rpm": rpm(t), "speed": 80.0]
            for (name, value) in extra(t) {
                values[name] = value
            }
            out.append((t, values))
            t += step
        }
        return out
    }

    /// The demo's reports, worked out once for all the tests: a loop takes a moment.
    private static var demoReports: [Double: PullReport] = [:]

    private func demoReport(_ tune: DemoDrive.Tune = .standard) throws -> PullReport {
        if let kept = Self.demoReports[tune.intakeStart] {
            return kept
        }
        let reading = try DemoDrive.reading(seconds: DemoDrive.loopSeconds, rules: rules, tune: tune)
        let reports = PullFinder.reports(in: reading, rules: rules)
        XCTAssertEqual(reports.count, 1)
        let report = try XCTUnwrap(reports.first)
        Self.demoReports[tune.intakeStart] = report
        return report
    }

    // MARK: The demo's pull

    func testTheDemosPullIsFoundWhereThePedalWentDown() throws {
        let report = try demoReport()
        XCTAssertEqual(report.start, DemoDrive.pullStart, accuracy: 0.4)
        XCTAssertEqual(report.start + report.duration, DemoDrive.pullEnd, accuracy: 0.3)
        XCTAssertFalse(report.isCoarse)
        XCTAssertGreaterThan(report.rowsPerSecond, 5)
        XCTAssertGreaterThan(report.rowCount, 40)
    }

    func testTheDemosPullReportsSpeedsBoostAndPower() throws {
        let report = try demoReport()
        XCTAssertEqual(PullFormat.Kind.speed.imperial(report.speedStart ?? 0), 45, accuracy: 1)
        XCTAssertEqual(PullFormat.Kind.speed.imperial(report.speedEnd ?? 0), 83, accuracy: 1.5)
        XCTAssertEqual(report.rpmHighest ?? 0, 5_400, accuracy: 150)
        XCTAssertLessThan(report.rpmLowest ?? .infinity, 2_500)

        let psi = PullFormat.Kind.boost.imperial(try XCTUnwrap(report.peakBoost))
        XCTAssertEqual(psi, 7, accuracy: 0.5)
        XCTAssertGreaterThan(report.peakBoostRPM ?? 0, 5_000)

        let power = try XCTUnwrap(report.peakPower)
        let torque = try XCTUnwrap(report.peakTorque)
        XCTAssertGreaterThan(power, 100)
        XCTAssertNotNil(report.peakPowerRPM)
        XCTAssertNotNil(report.peakTorqueRPM)
        // Torque is the power at its engine speed, as the Power screen works it out.
        if let rpm = report.peakPowerRPM, let atPeak = PowerEstimate.torque(horsepower: power, rpm: rpm) {
            XCTAssertGreaterThanOrEqual(torque, atPeak - 0.001)
        }
    }

    func testTheDemosPullReportsTimingTrimsAndTemperatures() throws {
        let report = try demoReport()
        XCTAssertEqual(report.advance?.lowest ?? 0, 10, accuracy: 1)
        XCTAssertEqual(report.longTrimBank1?.highest ?? 0, 2.3, accuracy: 0.2)
        XCTAssertEqual(report.longTrimBank2?.highest ?? 0, 1.6, accuracy: 0.2)
        XCTAssertNotNil(report.shortTrimBank1)
        XCTAssertNotNil(report.shortTrimBank2)
        XCTAssertNotNil(report.o2Voltage)
        XCTAssertGreaterThanOrEqual(report.o2Readings, 1)
        XCTAssertEqual(report.intakeStart ?? 0, 30, accuracy: 1)
        XCTAssertEqual(report.intakeRise ?? 0, 16, accuracy: 1.5)
        XCTAssertNotNil(report.coolantEnd)
        XCTAssertNotNil(report.transmissionEnd)
    }

    func testTheDemosUpshiftIsSecondToThirdNearFiftyFourHundred() throws {
        let report = try demoReport()
        XCTAssertEqual(report.shifts.count, 1)
        let shift = try XCTUnwrap(report.shifts.first)
        XCTAssertEqual(shift.fromGear, 2)
        XCTAssertEqual(shift.toGear, 3)
        XCTAssertEqual(shift.at, 11.4, accuracy: 0.25)
        XCTAssertEqual(shift.rpmBefore, 5_400, accuracy: 150)
    }

    func testTheTraceRunsAcrossThePull() throws {
        let report = try demoReport()
        XCTAssertEqual(report.trace.count, report.rowCount)
        XCTAssertEqual(report.trace.first?.seconds ?? -1, 0, accuracy: 0.001)
        XCTAssertTrue(report.trace.contains { $0.boost != nil && $0.rpm != nil })
    }

    func testAPullStartingPartWayIntoALoopIsFoundAtItsOwnTime() throws {
        let reading = try DemoDrive.reading(seconds: 60, rules: rules, startingAt: 20)
        let reports = PullFinder.reports(in: reading, rules: rules)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports.first?.start ?? 0, 28, accuracy: 0.4)
    }

    func testTwoLoopsGiveTwoPulls() throws {
        let reading = try DemoDrive.reading(seconds: 2 * DemoDrive.loopSeconds, rules: rules)
        XCTAssertEqual(PullFinder.reports(in: reading, rules: rules).count, 2)
    }

    // MARK: Edge cases

    func testNoPullWithThePedalNeverDown() throws {
        let reading = try csv(rows(seconds: 10, step: 0.15, pedal: { _ in 40 }))
        XCTAssertTrue(PullFinder.reports(in: reading, rules: rules).isEmpty)
    }

    func testAShortStabIsNotAPull() throws {
        let reading = try csv(rows(seconds: 10, step: 0.15, pedal: { t in t >= 3 && t < 4.2 ? 100 : 20 }))
        XCTAssertTrue(PullFinder.reports(in: reading, rules: rules).isEmpty)
    }

    func testAPullCutByTheEndOfTheRecordingCounts() throws {
        let reading = try csv(rows(seconds: 6, step: 0.15, pedal: { t in t >= 3 ? 100 : 20 }))
        let reports = PullFinder.reports(in: reading, rules: rules)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports.first?.start ?? 0, 3, accuracy: 0.16)
        XCTAssertEqual(reports.first?.duration ?? 0, 2.85, accuracy: 0.2)
    }

    func testAPullCutByTheEndTooSoonDoesNotCount() throws {
        let reading = try csv(rows(seconds: 6, step: 0.15, pedal: { t in t >= 5 ? 100 : 20 }))
        XCTAssertTrue(PullFinder.reports(in: reading, rules: rules).isEmpty)
    }

    func testOneLowRowDoesNotSplitAPull() throws {
        var made = rows(seconds: 10, step: 0.15, pedal: { t in t >= 2 && t < 7 ? 100 : 10 })
        let middle = made.firstIndex { $0.t >= 4.5 } ?? 0
        made[middle].values["accel_pedal"] = 60
        let reports = PullFinder.reports(in: try csv(made), rules: rules)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports.first?.duration ?? 0, 5, accuracy: 0.2)
    }

    func testOneUnreadRowDoesNotSplitAPull() throws {
        let made = rows(seconds: 10, step: 0.15, pedal: { t in t >= 2 && t < 7 ? 100 : 10 })
        let middle = made.firstIndex { $0.t >= 4.5 } ?? 0
        let reports = PullFinder.reports(in: try csv(made, missing: [middle: ["2101"]]), rules: rules)
        XCTAssertEqual(reports.count, 1)
    }

    func testALiftOfASecondSplitsAPull() throws {
        let made = rows(seconds: 12, step: 0.15, pedal: { t in (t >= 1 && t < 4) || (t >= 5 && t < 8) ? 100 : 10 })
        XCTAssertEqual(PullFinder.reports(in: try csv(made), rules: rules).count, 2)
    }

    func testAnOldRecordingOfOneRowASecond() throws {
        let made = rows(
            seconds: 12, step: 1,
            pedal: { t in t >= 3 && t <= 8 ? 100 : 15 },
            rpm: { t in t < 6 ? 2500 + 400 * t : 3000 + 300 * (t - 6) },
            extra: { t in ["gear_commanded": t < 6 ? 2 : 3] }
        )
        let reports = PullFinder.reports(in: try csv(made), rules: rules)
        XCTAssertEqual(reports.count, 1)
        let report = try XCTUnwrap(reports.first)
        XCTAssertEqual(report.start, 3, accuracy: 0.001)
        XCTAssertEqual(report.duration, 6, accuracy: 0.001)
        XCTAssertTrue(report.isCoarse)
        XCTAssertEqual(report.shifts.count, 1)
        XCTAssertEqual(report.shifts.first?.fromGear, 2)
        XCTAssertEqual(report.shifts.first?.toGear, 3)
        XCTAssertEqual(report.shifts.first?.rpmBefore ?? 0, 2500 + 400 * 5, accuracy: 10)
    }

    func testAnOldRecordingBridgesOneBadRow() throws {
        let made = rows(seconds: 12, step: 1, pedal: { t in t >= 2 && t <= 9 && t != 5 ? 100 : 15 })
        XCTAssertEqual(PullFinder.reports(in: try csv(made), rules: rules).count, 1)
    }

    func testWithoutTheCommandedGearAShiftIsFoundFromEngineSpeed() throws {
        // 2nd to 5,200 rpm at 4 s, then 3rd.
        let made = rows(
            seconds: 8, step: 0.15,
            pedal: { t in t >= 1 ? 100 : 15 },
            rpm: { t in t < 4 ? 3000 + 2200 * (t - 1) / 3 : max(3600, 5200 - 3200 * (t - 4)) + 250 * max(t - 4.5, 0) }
        )
        let reading = try csv(made, blocks: ["2101", "2103", "0133"])
        let report = try XCTUnwrap(PullFinder.reports(in: reading, rules: rules).first)
        XCTAssertEqual(report.shifts.count, 1)
        let shift = try XCTUnwrap(report.shifts.first)
        XCTAssertNil(shift.fromGear)
        XCTAssertEqual(shift.at, 4, accuracy: 0.16)
        XCTAssertEqual(shift.rpmBefore, 5_200, accuracy: 120)
    }

    func testMissingFieldsAreNilNotZero() throws {
        // Only the engine block: no barometer, trims, advance, gear or fluid temperature.
        let made = rows(seconds: 6, step: 0.15, pedal: { t in t >= 1 ? 100 : 15 })
        let report = try XCTUnwrap(PullFinder.reports(in: try csv(made, blocks: ["2101"]), rules: rules).first)
        XCTAssertNil(report.peakBoost)
        XCTAssertNil(report.peakBoostRPM)
        XCTAssertNil(report.advance)
        XCTAssertNil(report.longTrimBank1)
        XCTAssertNil(report.shortTrimBank2)
        XCTAssertNil(report.o2Voltage)
        XCTAssertEqual(report.o2Readings, 0)
        XCTAssertNil(report.transmissionEnd)
        XCTAssertTrue(report.shifts.isEmpty)
        XCTAssertNotNil(report.intakeStart)
        XCTAssertNotNil(report.peakPower)
        XCTAssertEqual(PullFormat.text(report.peakBoost, .boost), DriveFormat.none)
        XCTAssertFalse(PullFormat.headline(report).contains("psi"))
    }

    func testARecordingWithoutThePedalHasNoPulls() throws {
        let made = rows(seconds: 6, step: 0.15, pedal: { _ in 100 })
        XCTAssertTrue(PullFinder.reports(in: try csv(made, blocks: ["2103"]), rules: rules).isEmpty)
    }

    func testTheOxygenSensorReadingsAreCounted() throws {
        let made = rows(
            seconds: 6, step: 0.15, pedal: { t in t >= 1 ? 100 : 15 },
            extra: { t in ["o2_voltage": t < 2.5 ? 0.80 : (t < 4.5 ? 0.85 : 0.88)] }
        )
        let report = try XCTUnwrap(PullFinder.reports(in: try csv(made), rules: rules).first)
        XCTAssertEqual(report.o2Readings, 3)
        XCTAssertEqual(report.o2Voltage?.lowest ?? 0, 0.80, accuracy: 0.01)
        XCTAssertEqual(report.o2Voltage?.highest ?? 0, 0.88, accuracy: 0.01)
    }

    // MARK: Showing and comparing

    func testTheHeadlineSaysSpeedsLengthAndBoost() throws {
        let text = PullFormat.headline(try demoReport())
        XCTAssertTrue(text.hasPrefix("45 to 83 mph · 8."), text)
        XCTAssertTrue(text.contains("peak +7."), text)
        XCTAssertTrue(text.hasSuffix("psi"), text)
    }

    func testFormatting() {
        XCTAssertEqual(PullFormat.text(5400, .rpm), "5,400 rpm")
        XCTAssertEqual(PullFormat.text(48.26, .boost), "+7.0 psi")
        XCTAssertEqual(PullFormat.text(-20, .boost), "-2.9 psi")
        XCTAssertEqual(PullFormat.text(100, .temperature), "212 °F")
        XCTAssertEqual(PullFormat.text(12.5, .degrees), "12.5°")
        XCTAssertEqual(PullFormat.text(nil, .speed), DriveFormat.none)
        XCTAssertEqual(PullFormat.difference(30, 40, .temperature), "+18 °F")
        XCTAssertEqual(PullFormat.difference(40, 30, .temperatureChange), "-18 °F")
        XCTAssertEqual(PullFormat.difference(nil, 30, .temperature), DriveFormat.none)
        XCTAssertEqual(PullFormat.range(PullRange(lowest: -1.6, highest: 2.3), .trim), "-1.6 to +2.3 %")
        XCTAssertEqual(PullFormat.grouped(1_234_567), "1,234,567")
    }

    func testComparingACoolPullWithAHotOne() throws {
        let cool = try demoReport()
        let hot = try demoReport(.hotDay)
        let rows = PullComparison.rows(cool, hot)
        let ids = rows.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "each line once")

        let boost = try XCTUnwrap(rows.first { $0.id == "boost" })
        XCTAssertTrue(boost.difference.hasPrefix("-"), boost.difference)
        XCTAssertTrue(boost.a.hasSuffix("psi"))

        let intake = try XCTUnwrap(rows.first { $0.id == "intakeStart" })
        // 11 °C warmer is about 20 °F.
        XCTAssertEqual(intake.difference, "+20 °F")

        let advance = try XCTUnwrap(rows.first { $0.id == "advanceLow" })
        XCTAssertEqual(advance.difference, "-2.0°")

        let shift = try XCTUnwrap(rows.first { $0.id == "shift-2-3" })
        XCTAssertEqual(shift.title, "Shift 2 to 3")
        XCTAssertTrue(shift.a.hasSuffix("rpm"))
    }

    func testComparingAPullWithItselfShowsNoDifference() throws {
        let report = try demoReport()
        for row in PullComparison.rows(report, report) where row.difference != DriveFormat.none {
            XCTAssertFalse(row.difference.hasPrefix("+"), row.title)
            XCTAssertFalse(row.difference.hasPrefix("-"), row.title)
        }
    }

    func testAShiftOnlyOnePullHasShowsADash() throws {
        let cool = try demoReport()
        var other = cool
        other.shifts = []
        let row = try XCTUnwrap(PullComparison.rows(cool, other).first { $0.id == "shift-2-3" })
        XCTAssertEqual(row.b, DriveFormat.none)
        XCTAssertEqual(row.difference, DriveFormat.none)
    }

    func testAReportSurvivesTheCache() throws {
        let report = try demoReport()
        let data = try JSONEncoder().encode([report])
        XCTAssertEqual(try JSONDecoder().decode([PullReport].self, from: data), [report])
    }

    // MARK: The pedal's own range, and peaks that are not spikes

    func testThePedalIsMeasuredBetweenItsReleasedAndFlooredReadings() {
        let truck = PedalRange.standard
        XCTAssertEqual(truck.travel(at: 15.7), 0, accuracy: 0.001)
        XCTAssertEqual(truck.travel(at: 76.5), 100, accuracy: 0.001)
        // The most the pedal was pressed in the truck's first log: 38% of the way.
        XCTAssertEqual(truck.travel(at: 38.8), 38.0, accuracy: 0.1)
        // A pull begins at 67.4 on this sensor, not 85.
        XCTAssertEqual(truck.reading(atTravel: 85), 67.4, accuracy: 0.05)
        // Two readings too close to measure between fall back to the truck's own.
        let unset = PedalRange(released: 15.7, floored: 16)
        XCTAssertFalse(unset.isUsable)
        XCTAssertEqual(unset.travel(at: 76.5), 100, accuracy: 0.001)
    }

    func testAFlooredPedalThatReadsWellUnderAHundredIsStillAPull() throws {
        // On the floor this truck's sensor reads 76.5, not 100.
        let reading = try csv(rows(seconds: 10, step: 0.15, pedal: { t in t >= 2 && t < 7 ? 76.5 : 15.7 }))
        XCTAssertEqual(PullFinder.reports(in: reading, rules: rules).count, 1)
        // Held at 60 it is under three quarters of the way down: not a pull.
        let part = try csv(rows(seconds: 10, step: 0.15, pedal: { t in t >= 2 && t < 7 ? 60 : 15.7 }))
        XCTAssertTrue(PullFinder.reports(in: part, rules: rules).isEmpty)
    }

    func testThePedalsRangeDecidesWhatCountsAsDown() throws {
        let reading = try csv(rows(seconds: 10, step: 0.15, pedal: { t in t >= 2 && t < 7 ? 70 : 16 }))
        // Floored reads 73: 70 is 95% of the way down.
        XCTAssertEqual(PullFinder.reports(in: reading, rules: rules, pedal: PedalRange(released: 15.7, floored: 73)).count, 1)
        // Floored reads 90: 70 is 73% of the way down.
        XCTAssertTrue(PullFinder.reports(in: reading, rules: rules, pedal: PedalRange(released: 15.7, floored: 90)).isEmpty)
    }

    func testARowIsUnsettledWhileTheThrottleIsOpeningAndJustAfter() {
        let times = stride(from: 0.0, to: 3.0, by: 0.15).map { $0 }
        // Closed until 0.6 s, open by 0.75 s, held from there.
        let values: [[String: Double]] = times.map { ["throttle": $0 < 0.6 ? 18 : ($0 < 0.75 ? 50 : 80)] }
        let settled = PullFinder.settled(values: values, times: times)
        for (index, time) in times.enumerated() {
            let expected = time < 0.55 || time > 1.3
            if time > 0.55 && time < 1.2 {
                XCTAssertFalse(settled[index], "at \(time) s")
            } else if expected {
                XCTAssertTrue(settled[index], "at \(time) s")
            }
        }
        // A throttle that only creeps up is settled throughout.
        let creeping: [[String: Double]] = times.map { ["throttle": 20 + $0] }
        XCTAssertTrue(PullFinder.settled(values: creeping, times: times).allSatisfy { $0 })
        // Rows a second apart are compared with the row before.
        let coarse: [[String: Double]] = [["throttle": 18], ["throttle": 80], ["throttle": 80], ["throttle": 80]]
        XCTAssertEqual(PullFinder.settled(values: coarse, times: [0, 1, 2, 3]), [true, false, true, true])
        // Without the throttle nothing is held back.
        XCTAssertEqual(PullFinder.settled(values: [[:], [:]], times: [0, 1]), [true, true])
    }

    func testAPullsPeakBoostIgnoresTheRushOfAirAsTheThrottleOpens() throws {
        // Airflow leaps for two rows as the pedal goes down at low engine speed, then
        // settles to what the engine is really using.
        let made = rows(
            seconds: 8, step: 0.15, pedal: { t in t >= 1 ? 76.5 : 15.7 },
            rpm: { t in t < 1 ? 900 : 900 + (t - 1) * 500 },
            extra: { t in
                let rushing = t >= 1 && t < 1.3
                return [
                    "maf": rushing ? 60 : 8 + max(t - 1, 0) * 14, "iat": 20, "throttle": t >= 1 ? 80 : 18,
                    StandardFields.barometer.name: 81,
                ]
            }
        )
        let report = try XCTUnwrap(PullFinder.reports(in: try csv(made), rules: rules).first)
        // The peak is where the climb ends, not at the leap near 900 rpm.
        XCTAssertGreaterThan(report.peakBoostRPM ?? 0, 3500)
        XCTAssertGreaterThan(report.rpmHighest ?? 0, 4000)
    }
}
