import OBDCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One of the owner's pages: a title and a grid of gauges, with the link's state, the
/// menu and Mark that every page of the Dash has (`DashPageFrame`).
///
/// A gauge is a number or a graph of its last minute. Tapped, it shows its graph over a
/// longer span (see `GaugeChartView`).
///
/// Edit turns on arranging. A gauge can then be pressed, held and dragged: the others
/// move out of its way as it passes over them. It can also be switched between small and
/// wide or between number and graph, or removed, and the page can be renamed or deleted.
/// Every change is one of `PageLayout`'s operations, saved by `PageStore`.
struct CustomPageView: View {
    let page: CustomPage
    /// Whether this is the page on screen. A paged view builds the pages beside it
    /// early; the phone's sensors run only for the one in front.
    let isFront: Bool

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var isEditing: Bool
    @State private var isPicking = false
    @State private var isRenaming = false
    @State private var isDeleting = false
    @State private var newTitle = ""
    /// The gauge being dragged, from the moment it lifts until it is dropped.
    @State private var dragging: UUID?
    /// The value whose graph is showing.
    @State private var charted: Field?

    init(page: CustomPage, isFront: Bool = true, startInEditing: Bool = false) {
        self.page = page
        self.isFront = isFront
        _isEditing = State(initialValue: startInEditing)
    }

    private var isSideways: Bool { verticalSizeClass == .compact }

    /// Two units across upright, four sideways. A small gauge takes one, a wide one two.
    private var columns: Int { isSideways ? 4 : 2 }

    /// How far back a graph gauge reaches, and the most points it draws.
    private static let sparklineSeconds: TimeInterval = 60
    private static let sparklinePoints = 120

    /// A gauge of GPS speed, altitude, g or tilt keeps its sensor on while the page is
    /// in front.
    private var sensorsNeeded: Set<SensorHub.Sensor> {
        guard isFront else { return [] }
        return SensorHub.sensors(for: page.tiles.map { (tile: PageTile) -> String in tile.field })
    }

    var body: some View {
        DashPageFrame {
            // Arranging starts from the menu, so a touch while driving can't start it;
            // Done, rename and delete are on the page while arranging.
            if !isEditing {
                Button {
                    isEditing = true
                } label: {
                    Label("Edit page", systemImage: "slider.horizontal.3")
                }
            }
        } upright: {
            content(inset: 20)
        } sideways: {
            content(inset: 0)
        }
        .onChange(of: isEditing) { _, _ in
            dragging = nil
        }
        .usesPhoneSensors(sensorsNeeded)
        .sheet(isPresented: $isPicking) {
            GaugePicker(page: page)
                .environmentObject(model)
                .environmentObject(pages)
        }
        .sheet(item: $charted) { field in
            GaugeChartView(field: field)
                .environmentObject(history)
        }
        .alert("Rename page", isPresented: $isRenaming) {
            TextField("Name", text: $newTitle)
            Button("Save") {
                pages.update { $0.renamePage(page.id, to: newTitle) }
            }
            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog("Delete \(page.title)?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete page", role: .destructive) {
                pages.update { $0.removePage(page.id) }
            }
        }
    }

    /// The title, the gauges and, while arranging, the ways to change them. `inset` is
    /// the space at each side: upright the page has none of its own.
    private func content(inset: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if page.tiles.isEmpty {
                    Text("No gauges on this page yet.")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                } else {
                    grid
                }

                if isEditing || page.tiles.isEmpty {
                    Button {
                        isPicking = true
                    } label: {
                        Label("Add or remove gauges", systemImage: "plus.circle")
                    }
                    .buttonStyle(.bordered)
                }

                if isEditing && page.tiles.count > 1 {
                    Text("To move a gauge, press and hold it, then drag.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.horizontal, inset)
            .padding(.bottom, 24)
        }
        // A gauge let go between two others still counts as dropped.
        .onDrop(of: [UTType.text], delegate: GaugeDrop(target: nil, dragging: $dragging, move: move))
    }

    private func move(_ dragged: UUID, onto target: UUID) {
        pages.update { $0.moveTile(dragged, onto: target, onPage: page.id) }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            Text(page.title)
                .font(.title2.weight(.bold))
                .lineLimit(1)

            Spacer(minLength: 0)

            if isEditing {
                Menu {
                    Button("Rename") {
                        newTitle = page.title
                        isRenaming = true
                    }
                    Button("Delete page", role: .destructive) {
                        isDeleting = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Page options")
            }

            if isEditing {
                Button("Done") {
                    isEditing = false
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
            }
        }
    }

    private var grid: some View {
        TileGrid(columns: columns, spacing: 12) {
            ForEach(page.tiles) { tile in
                gauge(tile)
                    .layoutValue(key: TileUnits.self, value: tile.size.units)
            }
        }
        .animation(.snappy, value: page.tiles)
    }

    private func gauge(_ tile: PageTile) -> some View {
        let field = model.fields.first { $0.name == tile.field }
        return PageTileView(
            tile: tile,
            field: field,
            value: model.values[tile.field],
            sparkline: sparkline(for: tile),
            hold: hold(for: tile, field: field),
            isEditing: isEditing
        )
        .overlay(alignment: .topTrailing) {
            if isEditing {
                editButtons(for: tile)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if isEditing {
                kindButton(for: tile)
            }
        }
        .modifier(OpensChart(isOn: !isEditing && field != nil) {
            charted = field
        })
        .modifier(Reorderable(isOn: isEditing, tile: tile.id, dragging: $dragging, move: move))
    }

    /// A graph gauge's last minute, placed for drawing; nothing for a number gauge.
    private func sparkline(for tile: PageTile) -> [ValueHistory.PlotPoint] {
        guard tile.kind == .graph else { return [] }
        let now = Date()
        let samples = history.series(for: tile.field, seconds: Self.sparklineSeconds, points: Self.sparklinePoints)
        return ValueHistory.plot(samples, seconds: Self.sparklineSeconds, now: now)
    }

    /// "min 1,204 · max 5,310" for a wide number gauge, once there is a value.
    private func hold(for tile: PageTile, field: Field?) -> String? {
        guard tile.kind == .number, tile.size == .wide, let field = field,
              let low = history.minimum(for: tile.field),
              let high = history.maximum(for: tile.field) else { return nil }
        let lowText = Presentation.text(for: field, value: low).value
        let highText = Presentation.text(for: field, value: high).value
        return "min \(lowText) · max \(highText)"
    }

    /// Switches a gauge between number and graph. It sits in the gauge's bottom corner,
    /// as there is not room for a third button beside the title of a small gauge.
    private func kindButton(for tile: PageTile) -> some View {
        Button {
            pages.update { $0.toggleKind(ofTile: tile.id, onPage: page.id) }
        } label: {
            Image(systemName: tile.kind == .number ? "chart.xyaxis.line" : "number")
                .frame(width: 44, height: 44)
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityLabel(tile.kind == .number ? "Show as graph" : "Show as number")
    }

    private func editButtons(for tile: PageTile) -> some View {
        HStack(spacing: 0) {
            Button {
                pages.update { $0.toggleSize(ofTile: tile.id, onPage: page.id) }
            } label: {
                Image(systemName: tile.size == .small
                      ? "arrow.up.left.and.arrow.down.right"
                      : "arrow.down.right.and.arrow.up.left")
                    .frame(width: 40, height: 44)
            }
            .accessibilityLabel(tile.size == .small ? "Make wide" : "Make small")

            Button(role: .destructive) {
                pages.update { $0.removeTile(tile.id, fromPage: page.id) }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .frame(width: 40, height: 44)
            }
            .accessibilityLabel("Remove")
        }
        .font(.subheadline.weight(.semibold))
    }
}

// MARK: - A gauge

/// One gauge: its title, the value and unit, and below them a graph of the last minute
/// for a graph gauge, or for a wide number gauge the lowest and highest since they were
/// reset and, for a value with a natural full scale, a bar.
private struct PageTileView: View {
    let tile: PageTile
    let field: Field?
    let value: Double?
    let sparkline: [ValueHistory.PlotPoint]
    let hold: String?
    let isEditing: Bool

    private var title: String {
        field.map { Presentation.title(for: $0) } ?? tile.field
    }

    private var shown: (value: String, unit: String) {
        guard let field = field, let value = value else { return ("--", "") }
        return Presentation.text(for: field, value: value)
    }

    private var fraction: Double? {
        guard tile.kind == .number, tile.size == .wide, let field = field, let value = value else { return nil }
        return Presentation.fraction(for: field, value: value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                // The two edit buttons sit over the end of this line.
                .padding(.trailing, isEditing ? 72 : 0)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(shown.value)
                        .font(.system(size: tile.size == .wide ? 44 : 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(value == nil ? Color(uiColor: .tertiaryLabel) : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(shown.unit)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }

                if tile.kind == .graph {
                    Sparkline(points: sparkline)
                        .frame(height: tile.size == .wide ? 56 : 40)
                }

                if let hold = hold {
                    Text(hold)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                if let fraction = fraction {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(uiColor: .tertiarySystemFill))
                            Capsule().fill(Color.accentColor)
                                .frame(width: proxy.size.width * CGFloat(fraction))
                        }
                    }
                    .frame(height: 8)
                }
            }
            // The number-or-graph button sits in the bottom corner while editing.
            .padding(.trailing, isEditing ? 34 : 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibleValue)
    }

    private var accessibleValue: String {
        let reading = shown.unit.isEmpty ? shown.value : shown.value + " " + shown.unit
        guard let hold = hold else { return reading }
        return reading + ", " + hold
    }
}

/// A line of a value's last minute, scaled to fill its frame from lowest to highest.
/// Also drawn beside each value on the Data tab.
struct Sparkline: View {
    let points: [ValueHistory.PlotPoint]

    var body: some View {
        GeometryReader { proxy in
            line(in: proxy.size)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    private func line(in size: CGSize) -> Path {
        var path = Path()
        // Inset by half the line's width, so the highest and lowest are not cut off.
        let inset: CGFloat = 1
        let height = max(size.height - inset * 2, 0)
        for (index, point) in points.enumerated() {
            let location = CGPoint(
                x: CGFloat(point.x) * size.width,
                y: inset + height * CGFloat(1 - point.y)
            )
            if index == 0 {
                path.move(to: location)
            } else {
                path.addLine(to: location)
            }
        }
        return path
    }
}

/// When not arranging, a tap on a gauge shows its graph.
private struct OpensChart: ViewModifier {
    let isOn: Bool
    let open: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            Button(action: open) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows a graph")
        } else {
            content
        }
    }
}

// MARK: - The grid

/// How many of the grid's units a gauge takes.
private struct TileUnits: LayoutValueKey {
    static let defaultValue = 1
}

/// Lays gauges out in rows of equal units, in order, by `TilePacking`'s rule. Gauges that
/// share a row get the height of the tallest. Because the gauges are one flat list, a
/// change of order slides them to their new places.
private struct TileGrid: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let bottom = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(width: bounds.width, subviews: subviews)
        for (index, frame) in frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    /// Where each gauge goes, measured from the grid's top left corner.
    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let columns = max(self.columns, 1)
        let unit = max((width - spacing * CGFloat(columns - 1)) / CGFloat(columns), 0)
        let units = subviews.map { min(max($0[TileUnits.self], 1), columns) }

        var frames = [CGRect](repeating: .zero, count: subviews.count)
        var top: CGFloat = 0
        for row in TilePacking.rows(units: units, columns: columns) {
            var widths: [CGFloat] = []
            var height: CGFloat = 0
            for index in row {
                let across = unit * CGFloat(units[index]) + spacing * CGFloat(units[index] - 1)
                let fitted = subviews[index].sizeThatFits(ProposedViewSize(width: across, height: nil))
                widths.append(across)
                height = max(height, fitted.height)
            }

            var left: CGFloat = 0
            for (position, index) in row.enumerated() {
                frames[index] = CGRect(x: left, y: top, width: widths[position], height: height)
                left += widths[position] + spacing
            }
            top += height + spacing
        }
        return frames
    }
}

// MARK: - Moving a gauge

/// While arranging, lets a gauge be picked up and lets another be dragged over it.
private struct Reorderable: ViewModifier {
    let isOn: Bool
    let tile: UUID
    @Binding var dragging: UUID?
    let move: (UUID, UUID) -> Void

    func body(content: Content) -> some View {
        if isOn {
            content
                .onDrag {
                    dragging = tile
                    return NSItemProvider(object: tile.uuidString as NSString)
                }
                .onDrop(of: [UTType.text], delegate: GaugeDrop(target: tile, dragging: $dragging, move: move))
        } else {
            content
        }
    }
}

/// Moves the dragged gauge to wherever it is carried. It goes by the gauge this page saw
/// lifted, not by what the drag carries, so something dragged in from another app does
/// nothing.
private struct GaugeDrop: DropDelegate {
    /// The gauge under the finger, or nil for the space between gauges.
    let target: UUID?
    @Binding var dragging: UUID?
    let move: (UUID, UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging = dragging, let target = target, dragging != target else { return }
        move(dragging, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: dragging == nil ? .cancel : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let wasMoving = dragging != nil
        dragging = nil
        return wasMoving
    }
}

// MARK: - Choosing gauges

/// Every value the app has, ticked if it is on the page. Tap to add or remove. The values
/// read only for a recording are not offered (see `Presentation.gaugeChoices`); a gauge
/// for one already on a page stays there, and Edit removes it.
private struct GaugePicker: View {
    let page: CustomPage

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Presentation.gaugeChoices(model.fields)) { field in
                Button {
                    pages.update { layout in
                        if page.contains(field: field.name) {
                            layout.removeField(field.name, fromPage: page.id)
                        } else {
                            layout.addTile(field: field.name, toPage: page.id)
                        }
                    }
                } label: {
                    HStack {
                        Text(Presentation.title(for: field))
                            .foregroundStyle(Color.primary)
                        Spacer(minLength: 0)
                        if page.contains(field: field.name) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityLabel("On the page")
                        }
                    }
                }
            }
            .navigationTitle(page.title)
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
}
