import OBDCore
import SwiftUI

/// The fuel trims as a map: engine speed across, load down, and in each cell the average
/// trim the engine computer was applying there. With a recording, that recording's map;
/// without, the map built up across drives (`TrimMapStore`).
///
/// Pushed inside the Recordings tab's navigation stack, from "From all recordings" and
/// from a recording's Charts and details, so it has none of its own.
struct TrimMapView: View {
    let recording: Recording?

    @EnvironmentObject private var store: TrimMapStore
    @EnvironmentObject private var model: AppModel

    @State private var bank: TrimMap.Bank = .both
    @State private var kind: TrimMap.Kind = .long
    @State private var selection: TrimMap.Place?
    /// A recording's map, or the sample's, once worked out.
    @State private var worked: WorkedMap?
    @State private var isConfirmingReset = false

    /// For screenshots: a map made from the demo's drive in place of the stored one.
    private let isSample: Bool

    init(recording: Recording? = nil) {
        self.recording = recording
        isSample = recording == nil && LaunchOptions().sampleTrims
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let recording = recording {
                    Text("From the recording \(recording.name)")
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }
                if let failure = worked?.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DashColor.danger)
                } else if let map = shownMap {
                    content(map)
                } else {
                    ProgressView("Working out the map")
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding()
        }
        .background(Look.background)
        .navigationTitle("Fuel trims")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: loadID) {
            await load()
        }
        .confirmationDialog("Reset the fuel trim map?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset map", role: .destructive) {
                store.reset()
                selection = nil
            }
        } message: {
            Text("Every cell is emptied and the map starts again from now. This cannot be undone.")
        }
    }

    /// The map on screen: worked out here for a recording or the sample, else the store's.
    private var shownMap: TrimMap? {
        if recording != nil || isSample {
            return worked?.map
        }
        return store.map
    }

    /// The map built up across drives can be reset; a recording's or the sample's cannot.
    private var isStored: Bool {
        recording == nil && !isSample
    }

    private var loadID: String {
        if let recording = recording {
            return recording.id
        }
        return isSample ? "sample" : "stored"
    }

    @ViewBuilder
    private func content(_ map: TrimMap) -> some View {
        Picker("Bank", selection: $bank) {
            ForEach(TrimMap.Bank.allCases, id: \.self) { (choice: TrimMap.Bank) in
                Text(choice.title).tag(choice)
            }
        }
        .pickerStyle(.segmented)

        Picker("Trim", selection: $kind) {
            ForEach(TrimMap.Kind.allCases, id: \.self) { (choice: TrimMap.Kind) in
                Text(choice.title).tag(choice)
            }
        }
        .pickerStyle(.segmented)

        if map.isEmpty {
            Text(emptyText)
                .font(.callout)
                .foregroundStyle(Look.dim)
        }

        TrimMapGrid(map: map, bank: bank, kind: kind, selection: $selection)
            .padding(12)
            .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

        TrimMapDetailCard(map: map, place: selection)

        summary(map)

        Text("A positive trim is the engine computer adding fuel because the mixture read lean there; a negative one is it taking fuel away because it read rich. Only time with the engine warm is counted, and a cell needs a couple of seconds of data to be shown. At full throttle the short-term trim is not applied, so it reads zero there.")
            .font(.footnote)
            .foregroundStyle(Look.dim)
    }

    private var emptyText: String {
        if recording != nil {
            return "This recording has no fuel trims from a warm, running engine."
        }
        return "Nothing yet. The map fills in as the truck is driven with the engine warm."
    }

    /// The legend, the overall average, how much data there is, and the reset.
    private func summary(_ map: TrimMap) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                legendItem(TrimMapColor.addingFuel, "Adding fuel")
                legendItem(TrimMapColor.takingFuel, "Taking fuel away")
            }
            .frame(minHeight: 44)

            DriveValueRow(title: "Overall average", value: overallText(map))
            DriveValueRow(title: "Data in all", value: TrimMap.text(seconds: map.totalSeconds))
            if isStored, let since = map.since {
                DriveValueRow(title: "Since", value: since.formatted(date: .abbreviated, time: .shortened))
            }
            if isStored {
                Button(role: .destructive) {
                    isConfirmingReset = true
                } label: {
                    Text("Reset map")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func legendItem(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color)
                .frame(width: 18, height: 18)
            Text(title)
                .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private func overallText(_ map: TrimMap) -> String {
        guard let overall = map.overall(bank: bank, kind: kind) else { return DriveFormat.none }
        return TrimMap.text(percent: overall.percent)
    }

    /// Works out a recording's map, or the sample's, off the main thread.
    @MainActor
    private func load() async {
        guard recording != nil || isSample else { return }
        let rules = model.rules
        let csv = recording?.csv
        let sidecar = recording?.sidecar
        let task = Task.detached(priority: .userInitiated) { () -> WorkedMap in
            do {
                let reading: CaptureReading
                if let csv = csv {
                    // What `Recording.read()` does, from the file's places alone.
                    reading = try CaptureReading.load(csv: csv, sidecar: sidecar)
                } else {
                    reading = try DemoDrive.reading(seconds: 120, rules: rules)
                }
                return WorkedMap(map: TrimMap(reading: reading, rules: rules), failure: nil)
            } catch {
                return WorkedMap(map: nil, failure: error.localizedDescription)
            }
        }
        let result = await task.value
        worked = result
        if isSample && selection == nil {
            // The cruise, so that a screenshot shows the detail card.
            selection = TrimMap.Place(column: TrimMap.column(rpm: 2050), row: TrimMap.row(load: 35))
        }
    }
}

/// A map worked out off the main thread, or why it could not be.
private struct WorkedMap: Sendable {
    var map: TrimMap?
    var failure: String?
}

/// The grid: engine speed across the top, load down the side with the highest at the
/// top, one cell for each band of each. Tapping a cell selects it.
private struct TrimMapGrid: View {
    let map: TrimMap
    let bank: TrimMap.Bank
    let kind: TrimMap.Kind
    @Binding var selection: TrimMap.Place?

    private static let labelWidth: CGFloat = 26
    private static let cellHeight: CGFloat = 28
    private static let spacing: CGFloat = 2

    /// The rows from the top down: the highest load first.
    private var rowsTopDown: [Int] {
        Array((0..<TrimMap.rowCount).reversed())
    }

    private var columns: [Int] {
        Array(0..<TrimMap.columnCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Text("Engine speed, thousand rpm")
                .font(.caption)
                .foregroundStyle(Look.dim)
                .padding(.leading, Self.labelWidth + Self.spacing)
            HStack(spacing: Self.spacing) {
                Text("Load")
                    .font(.caption2)
                    .foregroundStyle(Look.dim)
                    .frame(width: Self.labelWidth, alignment: .trailing)
                ForEach(columns, id: \.self) { (column: Int) in
                    Text(TrimMap.rpmLabel(column: column))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Look.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(rowsTopDown, id: \.self) { (row: Int) in
                HStack(spacing: Self.spacing) {
                    Text("\(Int(TrimMap.loadRange(row: row).lower))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Look.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: Self.labelWidth, alignment: .trailing)
                        .accessibilityHidden(true)
                    ForEach(columns, id: \.self) { (column: Int) in
                        cell(TrimMap.Place(column: column, row: row))
                    }
                }
            }
        }
    }

    private func cell(_ place: TrimMap.Place) -> some View {
        TrimMapCell(percent: shownPercent(at: place), isSelected: selection == place)
            .frame(maxWidth: .infinity)
            .frame(height: Self.cellHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                selection = place
            }
            .accessibilityElement()
            .accessibilityLabel(accessibilityText(at: place))
            .accessibilityAddTraits(selection == place ? [.isButton, .isSelected] : [.isButton])
    }

    /// The cell's average, or nil when it has too little data to show.
    private func shownPercent(at place: TrimMap.Place) -> Double? {
        guard map.cell(at: place).seconds >= TrimMap.minimumShownSeconds else { return nil }
        return map.average(at: place, bank: bank, kind: kind)?.percent
    }

    private func accessibilityText(at place: TrimMap.Place) -> String {
        let bands = TrimMap.rpmText(column: place.column) + ", " + TrimMap.loadText(row: place.row)
        guard let percent = shownPercent(at: place) else { return bands + ", no data" }
        return bands + ", " + TrimMap.text(percent: percent)
    }
}

/// One cell: empty with no data, neutral near zero, and tinted more strongly the larger
/// the trim, one colour for adding fuel and another for taking it away.
private struct TrimMapCell: View {
    let percent: Double?
    let isSelected: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
    }

    var body: some View {
        ZStack {
            if let percent = percent {
                shape.fill(Look.track)
                shape.fill(TrimMapColor.tint(for: percent).opacity(TrimMap.strength(percent: percent)))
            } else {
                shape.strokeBorder(Look.track, lineWidth: 1)
            }
            if isSelected {
                shape.strokeBorder(Color.primary, lineWidth: 2.5)
            }
        }
    }
}

/// The selected cell in words: its bands, each bank's long, short and total trim, and
/// how much data is behind them.
private struct TrimMapDetailCard: View {
    let map: TrimMap
    let place: TrimMap.Place?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let place = place {
                VStack(alignment: .leading, spacing: 2) {
                    Text(TrimMap.rpmText(column: place.column))
                        .font(.headline)
                    Text(TrimMap.loadText(row: place.row))
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }
                if map.cell(at: place).seconds >= TrimMap.minimumShownSeconds {
                    table(place)
                    Text(TrimMap.text(seconds: map.cell(at: place).seconds) + " of data")
                        .font(.footnote)
                        .foregroundStyle(Look.dim)
                } else {
                    Text("Not enough data here yet.")
                        .foregroundStyle(Look.dim)
                }
            } else {
                Text("Tap a cell to see its trims.")
                    .foregroundStyle(Look.dim)
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func table(_ place: TrimMap.Place) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                Text("")
                    .gridColumnAlignment(.leading)
                ForEach(TrimMap.Kind.allCases, id: \.self) { (kind: TrimMap.Kind) in
                    Text(kind.title)
                        .font(.caption)
                        .foregroundStyle(Look.dim)
                }
            }
            bankRow(place, .one)
            bankRow(place, .two)
        }
    }

    private func bankRow(_ place: TrimMap.Place, _ bank: TrimMap.Bank) -> some View {
        GridRow {
            Text(bank.title)
            ForEach(TrimMap.Kind.allCases, id: \.self) { (kind: TrimMap.Kind) in
                Text(valueText(place, bank, kind))
                    .font(.title3.monospacedDigit().weight(.semibold))
            }
        }
    }

    private func valueText(_ place: TrimMap.Place, _ bank: TrimMap.Bank, _ kind: TrimMap.Kind) -> String {
        guard let average = map.average(at: place, bank: bank, kind: kind) else { return DriveFormat.none }
        return TrimMap.text(percent: average.percent)
    }
}
