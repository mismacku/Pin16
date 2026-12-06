import Charts
import OBDCore
import SwiftUI

/// One pull's report: the key numbers as cards, engine speed and estimated boost across
/// the pull, and its upshifts.
///
/// Pushed from the Pulls list, so it has no navigation stack of its own.
struct PullReportView: View {
    let pull: FoundPull

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PullHeading(pull: pull)

                if pull.report.isCoarse {
                    Label("One reading a second: short peaks can be missed.", systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(cards) { (card: PullCardModel) in
                        PullCard(card: card)
                    }
                }

                PullChartCard(report: pull.report)

                shiftsCard

                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Look.background.ignoresSafeArea())
        .navigationTitle("Pull \(pull.number)")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Cards

    private var cards: [PullCardModel] {
        let report = pull.report
        var out: [PullCardModel] = []
        out.append(PullCardModel(
            id: "boost", title: "Peak boost (estimated)",
            value: PullFormat.text(report.peakBoost, .boost),
            detail: atRPM(report.peakBoostRPM)
        ))
        out.append(PullCardModel(
            id: "power", title: "Peak power (estimated)",
            value: PullFormat.text(report.peakPower, .horsepower),
            detail: atRPM(report.peakPowerRPM)
        ))
        out.append(PullCardModel(
            id: "torque", title: "Peak torque (estimated)",
            value: PullFormat.text(report.peakTorque, .torque),
            detail: atRPM(report.peakTorqueRPM)
        ))
        out.append(PullCardModel(
            id: "speed", title: "Speed",
            value: speedRange,
            detail: PullFormat.text(report.duration, .seconds) + " at full throttle"
        ))
        out.append(PullCardModel(
            id: "rpm", title: "Engine speed",
            value: PullFormat.text(report.rpmHighest, .rpm),
            detail: "from " + PullFormat.text(report.rpmLowest, .rpm)
        ))
        out.append(PullCardModel(
            id: "advance", title: "Ignition advance",
            value: PullFormat.text(report.advance?.lowest, .degrees),
            detail: report.advance == nil ? "lowest" : "lowest, highest " + PullFormat.text(report.advance?.highest, .degrees)
        ))
        out.append(PullCardModel(
            id: "intake", title: "Intake air",
            value: PullFormat.text(report.intakeRise, .temperatureChange),
            detail: PullFormat.text(report.intakeStart, .temperature) + " to " + PullFormat.text(report.intakeEnd, .temperature)
        ))
        out.append(PullCardModel(
            id: "temps", title: "At the end",
            value: PullFormat.text(report.coolantEnd, .temperature),
            detail: "coolant; transmission fluid " + PullFormat.text(report.transmissionEnd, .temperature)
        ))
        out.append(PullCardModel(
            id: "longTrim", title: "Long trim",
            value: PullFormat.range(report.longTrimBank1, .trim),
            detail: "bank 1; bank 2 " + PullFormat.range(report.longTrimBank2, .trim)
        ))
        out.append(PullCardModel(
            id: "shortTrim", title: "Short trim",
            value: PullFormat.range(report.shortTrimBank1, .trim),
            detail: "bank 1; bank 2 " + PullFormat.range(report.shortTrimBank2, .trim)
        ))
        out.append(PullCardModel(
            id: "o2", title: "O2 sensor",
            value: PullFormat.range(report.o2Voltage, .volts),
            detail: o2Detail
        ))
        out.append(PullCardModel(
            id: "rows", title: "Readings",
            value: String(format: "%.1f a second", report.rowsPerSecond),
            detail: "\(report.rowCount) in all"
        ))
        return out
    }

    private var speedRange: String {
        let report = pull.report
        guard let start = report.speedStart, report.speedEnd != nil else {
            return PullFormat.text(report.speedEnd, .speed)
        }
        let first = String(format: "%.0f", PullFormat.Kind.speed.imperial(start))
        return first + " to " + PullFormat.text(report.speedEnd, .speed)
    }

    private var o2Detail: String {
        let count = pull.report.o2Readings
        if count == 0 {
            return "not recorded"
        }
        return count == 1 ? "one reading" : "\(count) readings"
    }

    private func atRPM(_ rpm: Double?) -> String {
        guard rpm != nil else { return " " }
        return "at " + PullFormat.text(rpm, .rpm)
    }

    // MARK: Shifts

    private var shiftsCard: some View {
        let report = pull.report
        return VStack(alignment: .leading, spacing: 6) {
            Text("UPSHIFTS")
                .font(.system(size: 12, weight: .semibold))
                .kerning(0.7)
                .foregroundStyle(Look.dim)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                if report.shifts.isEmpty {
                    Text("No upshift during this pull.")
                        .foregroundStyle(Look.dim)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                }
                ForEach(report.shifts.indices, id: \.self) { (index: Int) in
                    PullShiftRow(
                        title: PullFormat.shiftTitle(report.shifts[index], number: index + 1),
                        rpm: PullFormat.text(report.shifts[index].rpmBefore, .rpm),
                        when: String(format: "%.1f s in", max(report.shifts[index].at - report.start, 0))
                    )
                    if index < report.shifts.count - 1 {
                        Divider()
                            .padding(.leading, 14)
                    }
                }
            }
            .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var footnote: String {
        "Boost, power and torque are estimates worked out from airflow, intake air temperature and engine speed, power and torque the same way as on the Power screen. Read them as a trend from pull to pull, not as a measurement."
    }
}

/// The recording a pull is from, and when.
struct PullHeading: View {
    let pull: FoundPull

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pull.recordingName)
                .font(.title3.weight(.semibold))
            Text(pull.started + ", pull \(pull.number) " + PullFormat.startText(pull.report))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What one card shows.
struct PullCardModel: Identifiable {
    let id: String
    let title: String
    let value: String
    let detail: String
}

/// One of the report's key numbers, in the style of the Data and Dash screens.
struct PullCard: View {
    let card: PullCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Look.dim)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(card.value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(card.detail)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .padding(12)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// One upshift: the gears, the engine speed just before it and when.
private struct PullShiftRow: View {
    let title: String
    let rpm: String
    let when: String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.body.weight(.semibold))
            Spacer(minLength: 0)
            Text(rpm)
                .font(.body)
                .monospacedDigit()
            Text(when)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
                .frame(width: 64, alignment: .trailing)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
    }
}

/// One point of a pull's chart, in displayed units.
private struct PullChartPoint: Identifiable {
    let id: Int
    let seconds: Double
    let value: Double
}

/// Engine speed and estimated boost across the pull, one above the other on the same
/// time scale, with a dashed line at each upshift.
private struct PullChartCard: View {
    let report: PullReport

    var body: some View {
        let rpm = rpmPoints
        let boost = boostPoints
        VStack(alignment: .leading, spacing: 12) {
            chartTitle("Engine speed", unit: "rpm")
            if rpm.count >= 2 {
                lineChart(rpm, color: Look.accent, name: "Engine speed")
                    .frame(height: 150)
            } else {
                missing
            }
            chartTitle("Boost (estimated)", unit: "psi")
            if boost.count >= 2 {
                lineChart(boost, color: DashColor.boost, name: "Boost")
                    .frame(height: 150)
            } else {
                missing
            }
        }
        .padding(14)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var missing: some View {
        Text("Not in this recording.")
            .font(.subheadline)
            .foregroundStyle(Look.dim)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func chartTitle(_ title: String, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            Text(unit)
                .font(.caption)
                .foregroundStyle(Look.dim)
        }
    }

    private func lineChart(_ points: [PullChartPoint], color: Color, name: String) -> some View {
        Chart {
            ForEach(points) { (point: PullChartPoint) in
                LineMark(
                    x: .value("Seconds", point.seconds),
                    y: .value(name, point.value)
                )
                .foregroundStyle(color)
            }
            ForEach(shiftSeconds, id: \.self) { (seconds: Double) in
                RuleMark(x: .value("Shift", seconds))
                    .foregroundStyle(Look.dim)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartXScale(domain: 0...max(report.duration, 1))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks { (value: AxisValue) in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    Text(String(format: "%.0f s", value.as(Double.self) ?? 0))
                }
            }
        }
        .accessibilityLabel("\(name) across the pull")
    }

    private var shiftSeconds: [Double] {
        report.shifts.map { (shift: PullShift) -> Double in shift.at - report.start }
    }

    private var rpmPoints: [PullChartPoint] {
        var out: [PullChartPoint] = []
        for (index, point) in report.trace.enumerated() {
            if let rpm = point.rpm {
                out.append(PullChartPoint(id: index, seconds: point.seconds, value: rpm))
            }
        }
        return out
    }

    private var boostPoints: [PullChartPoint] {
        var out: [PullChartPoint] = []
        for (index, point) in report.trace.enumerated() {
            if let boost = point.boost {
                out.append(PullChartPoint(id: index, seconds: point.seconds, value: PullFormat.Kind.boost.imperial(boost)))
            }
        }
        return out
    }
}
