import Charts
import OBDCore
import SwiftUI

/// One value over the last half minute, two minutes or ten, with its lowest and highest
/// since they were last reset. Shown as a sheet when a gauge is tapped.
///
/// It watches only the history, which changes a few times a second, so the graph is not
/// redrawn on every reply from the truck.
struct GaugeChartView: View {
    let field: Field

    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var span: Span = .twoMinutes

    /// How far back the graph reaches.
    enum Span: Int, CaseIterable, Identifiable {
        case halfMinute = 30
        case twoMinutes = 120
        case tenMinutes = 600

        var id: Int { rawValue }

        var seconds: TimeInterval { TimeInterval(rawValue) }

        var label: String {
            switch self {
            case .halfMinute: return "30 s"
            case .twoMinutes: return "2 min"
            case .tenMinutes: return "10 min"
            }
        }
    }

    /// The most points drawn, whatever the span: about one per point of screen width.
    private static let points = 300

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                CurrentReading(field: field, sample: history.latest(for: field.name))

                HoldRow(
                    field: field,
                    minimum: history.minimum(for: field.name),
                    maximum: history.maximum(for: field.name),
                    reset: { history.resetExtremes(for: field.name) }
                )

                Picker("Span", selection: $span) {
                    ForEach(Span.allCases) { span in
                        Text(span.label).tag(span)
                    }
                }
                .pickerStyle(.segmented)

                chart
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
            }
            .padding()
            .navigationTitle(Presentation.title(for: field))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var chart: some View {
        let now = Date()
        let points = chartPoints()
        if points.count < 2 {
            Text("No readings in the last \(span.label).")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart(points) { point in
                LineMark(
                    x: .value("Time", point.time),
                    y: .value(unit, point.value)
                )
                .foregroundStyle(Color.accentColor)
            }
            .chartXScale(domain: now.addingTimeInterval(-span.seconds)...now)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(unit)
        }
    }

    /// The displayed unit, the way `Presentation.text(for:value:)` converts the value.
    private var unit: String {
        ImperialUnits.convert(0, unit: field.unit).unit
    }

    /// The span's samples, converted to displayed units.
    private func chartPoints() -> [ChartPoint] {
        let samples = history.series(for: field.name, seconds: span.seconds, points: Self.points)
        var points: [ChartPoint] = []
        points.reserveCapacity(samples.count)
        for (index, sample) in samples.enumerated() {
            let shown = ImperialUnits.convert(sample.value, unit: field.unit).value
            points.append(ChartPoint(id: index, time: sample.time, value: shown))
        }
        return points
    }
}

/// One point of the graph, in displayed units.
private struct ChartPoint: Identifiable {
    let id: Int
    let time: Date
    let value: Double
}

/// The latest value, large, with its unit.
private struct CurrentReading: View {
    let field: Field
    let sample: ValueHistory.Sample?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(shown.value)
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(shown.unit)
                .font(.title3)
                .foregroundStyle(Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var shown: (value: String, unit: String) {
        guard let sample = sample else { return ("—", "") }
        return Presentation.text(for: field, value: sample.value)
    }
}

/// The lowest and highest since the last reset, and the button that resets them.
private struct HoldRow: View {
    let field: Field
    let minimum: Double?
    let maximum: Double?
    let reset: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            hold("Min", minimum)
            hold("Max", maximum)
            Spacer(minLength: 0)
            Button("Reset min/max", action: reset)
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(minimum == nil)
        }
    }

    private func hold(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.secondary)
            Text(value.map { Presentation.text(for: field, value: $0).value } ?? "—")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
