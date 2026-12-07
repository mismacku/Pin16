import OBDCore
import SwiftUI

/// One of the app's instruments as a page of the Dash. `isFront` is whether the page is
/// the one on screen: a paged view builds the pages beside it early, and the phone's
/// sensors should run only for the one in front.
struct DashInstrumentPage: View {
    let instrument: CustomPage.Instrument
    let isFront: Bool

    var body: some View {
        switch instrument {
        case .trip:
            TripView()
        case .timers:
            TimersView()
        case .power:
            PowerView()
        case .gforce:
            GForceView(isFront: isFront)
        case .inclinometer:
            InclinometerView(isFront: isFront)
        case .map:
            TrackMapView(isFront: isFront)
        }
    }
}

extension CustomPage.Instrument {
    /// The instrument's symbol in the lists that add and arrange pages.
    var symbol: String {
        switch self {
        case .trip: return "fuelpump"
        case .timers: return "stopwatch"
        case .power: return "bolt"
        case .gforce: return "circle.dotted"
        case .inclinometer: return "angle"
        case .map: return "map"
        }
    }
}

// MARK: - Parts the instrument pages share

/// An instrument page's name at its top, as a page of gauges has its own.
struct DashPageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title2.weight(.bold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// What a figure on an instrument page rests on, or how to read it, in small quiet type
/// under the figures.
struct DashNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Numbers for the big figures, which carry their unit apart from the number.
enum DashFigure {
    /// A number to a number of decimal places, as `DriveFormat.value` writes it but
    /// without the unit, or `DriveFormat.none` while there is none.
    static func number(_ value: Double?, decimals: Int) -> String {
        guard let value = value, value.isFinite else { return DriveFormat.none }
        return String(format: "%.\(max(decimals, 0))f", value)
    }

    /// The unit to show beside a number: none beside the placeholder.
    static func unit(_ unit: String, for value: Double?) -> String {
        value == nil ? "" : unit
    }
}

// MARK: - A table of figures

/// One figure in a table: the number, its unit, and a quieter line under it (where a
/// timed pass ended, how fast).
struct DashTableFigure {
    var value: String
    var unit: String = ""
    var detail: String = ""
}

/// One line of a table: what it measures, then its figure in each column. A `small`
/// line is words more than a figure (a date), and is set smaller.
struct DashTableLine: Identifiable {
    let title: String
    let figures: [DashTableFigure]
    var small = false

    var id: String { title }
}

/// Figures for two or three things measured the same way, side by side on a card (this
/// drive and the Trip; this run, the last and the best): a column for each, a line for
/// each measure. The titles are those of the Dash's cells, the figures large enough to
/// read at arm's length.
struct DashFigureTable: View {
    let columns: [String]
    let lines: [DashTableLine]
    /// The size of the figures.
    let figure: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: figure >= 22 ? 12 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: 1)
                    .accessibilityHidden(true)
                ForEach(columns, id: \.self) { (column: String) in
                    DashCellTitle(column)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                }
            }
            ForEach(lines) { (line: DashTableLine) in
                lineRow(line)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func lineRow(_ line: DashTableLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            DashCellTitle(line.title)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            ForEach(line.figures.indices, id: \.self) { (index: Int) in
                cell(line.figures[index], line: line, column: index < columns.count ? columns[index] : "")
            }
        }
    }

    private func cell(_ shown: DashTableFigure, line: DashTableLine, column: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.small {
                Text(shown.value)
                    .font(.footnote)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                CellFigure(text: shown.value, unit: shown.unit, size: figure)
            }
            if !shown.detail.isEmpty {
                Text(shown.detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(column.isEmpty ? line.title : column + ", " + line.title)
        .accessibilityValue(spoken(shown))
    }

    private func spoken(_ shown: DashTableFigure) -> String {
        var text = shown.value == DriveFormat.none ? "none" : shown.value
        if !shown.unit.isEmpty {
            text += " " + shown.unit
        }
        if !shown.detail.isEmpty {
            text += ", " + shown.detail
        }
        return text
    }
}
