import Foundation

/// One gauge on a custom page: which value it shows, how much room it takes and whether
/// it is a number or a graph.
public struct PageTile: Codable, Equatable, Identifiable, Sendable {

    public enum Size: String, Codable, Sendable {
        /// Half the width of an upright phone.
        case small
        /// The full width of an upright phone.
        case wide

        /// How many of a page's columns the tile takes.
        public var units: Int { self == .small ? 1 : 2 }

        public var toggled: Size { self == .small ? .wide : .small }
    }

    public enum Kind: String, Codable, Sendable {
        /// The value as a number.
        case number
        /// The value as a number over a line of its last minute.
        case graph

        public var toggled: Kind { self == .number ? .graph : .number }
    }

    public var id: UUID
    /// The value's name, as the rules file has it ("rpm").
    public var field: String
    public var size: Size
    public var kind: Kind

    public init(id: UUID = UUID(), field: String, size: Size = .small, kind: Kind = .number) {
        self.id = id
        self.field = field
        self.size = size
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case field
        case size
        case kind
    }

    /// Layouts saved before tiles had a kind have no `kind` key: those tiles are numbers.
    /// So is a kind this version does not know.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        field = try container.decode(String.self, forKey: .field)
        size = try container.decode(Size.self, forKey: .size)
        kind = (try? container.decodeIfPresent(Kind.self, forKey: .kind)) ?? .number
    }
}

/// A page the owner has laid out: a title and tiles in reading order.
public struct CustomPage: Codable, Equatable, Identifiable, Sendable {

    public var id: UUID
    public var title: String
    public var tiles: [PageTile]

    public init(id: UUID = UUID(), title: String, tiles: [PageTile] = []) {
        self.id = id
        self.title = title
        self.tiles = tiles
    }

    public func contains(field: String) -> Bool {
        tiles.contains { $0.field == field }
    }

    /// The tiles in rows `columns` units across, in order.
    public func rows(columns: Int) -> [[PageTile]] {
        TilePacking.rows(units: tiles.map(\.size.units), columns: columns)
            .map { row in row.map { tiles[$0] } }
    }
}

/// How tiles fall into rows. The page's grid on screen uses the same rule.
public enum TilePacking {

    /// The positions of the tiles in each row of a grid `columns` units across, given how
    /// many units each tile takes. Tiles keep their order; one that does not fit in what
    /// is left of a row starts the next, and one wider than the grid takes a whole row.
    public static func rows(units: [Int], columns: Int) -> [[Int]] {
        let columns = max(columns, 1)
        var rows: [[Int]] = []
        var row: [Int] = []
        var used = 0
        for (index, wanted) in units.enumerated() {
            let width = min(max(wanted, 1), columns)
            if used + width > columns {
                rows.append(row)
                row = []
                used = 0
            }
            row.append(index)
            used += width
        }
        if !row.isEmpty {
            rows.append(row)
        }
        return rows
    }
}

/// Every custom page, and the only ways they change. The screens call these and save the
/// result; nothing here touches the adapter or the truck.
public struct PageLayout: Codable, Equatable, Sendable {

    public static let currentVersion = 1

    public var version: Int
    public var pages: [CustomPage]

    public init(pages: [CustomPage] = []) {
        self.version = Self.currentVersion
        self.pages = pages
    }

    // MARK: Pages

    /// Adds an empty page at the end and returns its id. Without a title it is "Page N".
    @discardableResult
    public mutating func addPage(title: String? = nil) -> UUID {
        let trimmed = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let page = CustomPage(title: trimmed.isEmpty ? "Page \(pages.count + 1)" : trimmed)
        pages.append(page)
        return page.id
    }

    public mutating func removePage(_ id: UUID) {
        pages.removeAll { $0.id == id }
    }

    /// Renames a page. An empty name is ignored.
    public mutating func renamePage(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[index].title = trimmed
    }

    // MARK: Tiles

    /// Adds a tile for a value at the end of a page. A value already on the page is not
    /// added twice.
    public mutating func addTile(field: String, size: PageTile.Size = .small, kind: PageTile.Kind = .number,
                                 toPage id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }),
              !pages[index].contains(field: field) else { return }
        pages[index].tiles.append(PageTile(field: field, size: size, kind: kind))
    }

    public mutating func removeTile(_ tile: UUID, fromPage id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[index].tiles.removeAll { $0.id == tile }
    }

    public mutating func removeField(_ field: String, fromPage id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[index].tiles.removeAll { $0.field == field }
    }

    /// Switches a tile between small and wide.
    public mutating func toggleSize(ofTile tile: UUID, onPage id: UUID) {
        guard let page = pages.firstIndex(where: { $0.id == id }),
              let index = pages[page].tiles.firstIndex(where: { $0.id == tile }) else { return }
        pages[page].tiles[index].size = pages[page].tiles[index].size.toggled
    }

    /// Switches a tile between a number and a graph.
    public mutating func toggleKind(ofTile tile: UUID, onPage id: UUID) {
        guard let page = pages.firstIndex(where: { $0.id == id }),
              let index = pages[page].tiles.firstIndex(where: { $0.id == tile }) else { return }
        pages[page].tiles[index].kind = pages[page].tiles[index].kind.toggled
    }

    /// Moves a tile to where another one is, as when one is dragged and dropped on the
    /// other: it lands after the target when moved down the page and before it when moved
    /// up, so a drop always changes the order.
    public mutating func moveTile(_ tile: UUID, onto target: UUID, onPage id: UUID) {
        guard tile != target,
              let page = pages.firstIndex(where: { $0.id == id }),
              let from = pages[page].tiles.firstIndex(where: { $0.id == tile }),
              let to = pages[page].tiles.firstIndex(where: { $0.id == target }) else { return }
        let moved = pages[page].tiles.remove(at: from)
        pages[page].tiles.insert(moved, at: to)
    }

    // MARK: Saving

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a saved layout. One written by a newer version of the app is refused rather
    /// than half understood.
    public init(data: Data) throws {
        let decoded = try JSONDecoder().decode(PageLayout.self, from: data)
        guard decoded.version <= Self.currentVersion else {
            throw OBDError.malformed("saved pages are from a newer version (\(decoded.version))")
        }
        self = decoded
    }

    // MARK: Sample

    /// A filled-in layout for screenshots and the demo. It is never saved.
    public static var sample: PageLayout {
        var layout = PageLayout()
        let engine = layout.addPage(title: "Engine")
        layout.addTile(field: "rpm", size: .wide, toPage: engine)
        layout.addTile(field: "coolant", toPage: engine)
        layout.addTile(field: "iat", toPage: engine)
        layout.addTile(field: "throttle", size: .wide, kind: .graph, toPage: engine)
        layout.addTile(field: "advance", toPage: engine)
        layout.addTile(field: "maf", toPage: engine)
        layout.addTile(field: "trim_b1", toPage: engine)
        layout.addTile(field: "trim_b2", toPage: engine)

        let transmission = layout.addPage(title: "Transmission")
        layout.addTile(field: "gear_commanded", toPage: transmission)
        layout.addTile(field: "gear_bits", toPage: transmission)
        layout.addTile(field: "atf_temp", size: .wide, toPage: transmission)
        layout.addTile(field: "lockup", toPage: transmission)
        layout.addTile(field: "speed", toPage: transmission)
        return layout
    }
}
