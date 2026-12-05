import OBDCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One of the owner's pages: a title and a grid of gauges.
///
/// Edit turns on arranging. A gauge can then be pressed, held and dragged: the others
/// move out of its way as it passes over them. It can also be switched between small and
/// wide, or removed, and the page can be renamed or deleted. Every change is one of
/// `PageLayout`'s operations, saved by `PageStore`.
struct CustomPageView: View {
    let page: CustomPage

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var isEditing: Bool
    @State private var isPicking = false
    @State private var isRenaming = false
    @State private var isDeleting = false
    @State private var newTitle = ""
    /// The gauge being dragged, from the moment it lifts until it is dropped.
    @State private var dragging: UUID?

    init(page: CustomPage, startInEditing: Bool = false) {
        self.page = page
        _isEditing = State(initialValue: startInEditing)
    }

    /// Two units across upright, four sideways. A small gauge takes one, a wide one two.
    private var columns: Int { verticalSizeClass == .compact ? 4 : 2 }

    var body: some View {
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
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        // A gauge let go between two others still counts as dropped.
        .onDrop(of: [UTType.text], delegate: GaugeDrop(target: nil, dragging: $dragging, move: move))
        .onChange(of: isEditing) { _, _ in
            dragging = nil
        }
        .sheet(isPresented: $isPicking) {
            GaugePicker(page: page)
                .environmentObject(model)
                .environmentObject(pages)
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

            Button(isEditing ? "Done" : "Edit") {
                isEditing.toggle()
            }
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44)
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
        PageTileView(
            tile: tile,
            field: model.fields.first { $0.name == tile.field },
            value: model.values[tile.field],
            isEditing: isEditing
        )
        .overlay(alignment: .topTrailing) {
            if isEditing {
                editButtons(for: tile)
            }
        }
        .modifier(Reorderable(isOn: isEditing, tile: tile.id, dragging: $dragging, move: move))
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

/// One gauge: its title, the value and unit, and for a wide gauge with a natural full
/// scale, a bar.
private struct PageTileView: View {
    let tile: PageTile
    let field: Field?
    let value: Double?
    let isEditing: Bool

    private var title: String {
        field.map { Presentation.title(for: $0) } ?? tile.field
    }

    private var shown: (value: String, unit: String) {
        guard let field = field, let value = value else { return ("--", "") }
        return Presentation.text(for: field, value: value)
    }

    private var fraction: Double? {
        guard tile.size == .wide, let field = field, let value = value else { return nil }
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
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(shown.unit.isEmpty ? shown.value : shown.value + " " + shown.unit)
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

/// Every value the app has, ticked if it is on the page. Tap to add or remove.
private struct GaugePicker: View {
    let page: CustomPage

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var pages: PageStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Presentation.ordered(model.fields)) { field in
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
