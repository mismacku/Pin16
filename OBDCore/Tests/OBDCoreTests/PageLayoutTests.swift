import XCTest
@testable import OBDCore

final class PageLayoutTests: XCTestCase {

    private func fields(_ page: CustomPage) -> [String] {
        page.tiles.map(\.field)
    }

    func testPagesAreAddedNamedRenamedAndRemoved() {
        var layout = PageLayout()
        let first = layout.addPage()
        let second = layout.addPage(title: "  Towing ")
        XCTAssertEqual(layout.pages.map(\.title), ["Page 1", "Towing"])

        layout.renamePage(first, to: " Engine ")
        layout.renamePage(second, to: "   ")
        XCTAssertEqual(layout.pages.map(\.title), ["Engine", "Towing"])

        layout.removePage(first)
        XCTAssertEqual(layout.pages.map(\.id), [second])
        layout.removePage(first)
        XCTAssertEqual(layout.pages.count, 1)
    }

    func testAValueGoesOnAPageOnce() {
        var layout = PageLayout()
        let page = layout.addPage()
        layout.addTile(field: "rpm", size: .wide, toPage: page)
        layout.addTile(field: "coolant", toPage: page)
        layout.addTile(field: "rpm", toPage: page)
        layout.addTile(field: "load", toPage: UUID())

        XCTAssertEqual(fields(layout.pages[0]), ["rpm", "coolant"])
        XCTAssertEqual(layout.pages[0].tiles[0].size, .wide)
        XCTAssertTrue(layout.pages[0].contains(field: "coolant"))

        layout.removeField("rpm", fromPage: page)
        XCTAssertEqual(fields(layout.pages[0]), ["coolant"])
        layout.removeTile(layout.pages[0].tiles[0].id, fromPage: page)
        XCTAssertEqual(layout.pages[0].tiles, [])
    }

    func testDroppingATileOnAnotherAlwaysChangesTheOrder() {
        var layout = PageLayout()
        let page = layout.addPage()
        for name in ["a", "b", "c", "d"] {
            layout.addTile(field: name, toPage: page)
        }
        func id(_ name: String) -> UUID {
            layout.pages[0].tiles.first { $0.field == name }!.id
        }

        // Down the page: it lands after the tile it was dropped on.
        layout.moveTile(id("a"), onto: id("c"), onPage: page)
        XCTAssertEqual(fields(layout.pages[0]), ["b", "c", "a", "d"])

        // Up the page: it lands before it.
        layout.moveTile(id("d"), onto: id("b"), onPage: page)
        XCTAssertEqual(fields(layout.pages[0]), ["d", "b", "c", "a"])

        // Neighbours swap, either way.
        layout.moveTile(id("d"), onto: id("b"), onPage: page)
        XCTAssertEqual(fields(layout.pages[0]), ["b", "d", "c", "a"])
        layout.moveTile(id("c"), onto: id("d"), onPage: page)
        XCTAssertEqual(fields(layout.pages[0]), ["b", "c", "d", "a"])

        // Onto itself, or with a tile that is not there: nothing happens.
        let before = layout
        layout.moveTile(id("a"), onto: id("a"), onPage: page)
        layout.moveTile(UUID(), onto: id("a"), onPage: page)
        layout.moveTile(id("a"), onto: UUID(), onPage: page)
        XCTAssertEqual(layout, before)
    }

    func testATileSwitchesBetweenSmallAndWide() {
        var layout = PageLayout()
        let page = layout.addPage()
        layout.addTile(field: "rpm", toPage: page)
        let tile = layout.pages[0].tiles[0].id

        layout.toggleSize(ofTile: tile, onPage: page)
        XCTAssertEqual(layout.pages[0].tiles[0].size, .wide)
        layout.toggleSize(ofTile: tile, onPage: page)
        XCTAssertEqual(layout.pages[0].tiles[0].size, .small)
    }

    func testATileSwitchesBetweenNumberAndGraph() {
        var layout = PageLayout()
        let page = layout.addPage()
        layout.addTile(field: "rpm", toPage: page)
        layout.addTile(field: "coolant", kind: .graph, toPage: page)
        XCTAssertEqual(layout.pages[0].tiles.map(\.kind), [.number, .graph])
        let tile = layout.pages[0].tiles[0].id

        layout.toggleKind(ofTile: tile, onPage: page)
        XCTAssertEqual(layout.pages[0].tiles.map(\.kind), [.graph, .graph])
        layout.toggleKind(ofTile: tile, onPage: page)
        XCTAssertEqual(layout.pages[0].tiles.map(\.kind), [.number, .graph])

        // A tile or page that is not there: nothing happens.
        let before = layout
        layout.toggleKind(ofTile: UUID(), onPage: page)
        layout.toggleKind(ofTile: tile, onPage: UUID())
        XCTAssertEqual(layout, before)
    }

    func testALayoutSavedBeforeTilesHadAKindLoadsAsNumbers() throws {
        // As the first version of the app wrote it, with no "kind" key.
        let saved = """
        {"pages":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tiles":[\
        {"field":"rpm","id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","size":"wide"},\
        {"field":"coolant","id":"8F9619FF-8B86-D011-B42D-00C04FC964FF","size":"small"}],\
        "title":"Engine"}],"version":1}
        """
        let layout = try PageLayout(data: Data(saved.utf8))
        XCTAssertEqual(layout.pages.map(\.title), ["Engine"])
        XCTAssertEqual(layout.pages[0].tiles.map(\.field), ["rpm", "coolant"])
        XCTAssertEqual(layout.pages[0].tiles.map(\.size), [.wide, .small])
        XCTAssertEqual(layout.pages[0].tiles.map(\.kind), [.number, .number])
    }

    func testAKindThisVersionDoesNotKnowLoadsAsANumber() throws {
        let saved = """
        {"pages":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tiles":[\
        {"field":"rpm","id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"dial","size":"small"},\
        {"field":"iat","id":"8F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"graph","size":"small"}],\
        "title":"Engine"}],"version":1}
        """
        let layout = try PageLayout(data: Data(saved.utf8))
        XCTAssertEqual(layout.pages[0].tiles.map(\.kind), [.number, .graph])
    }

    func testRowsKeepTheOrderAndNeverOverfill() {
        let page = CustomPage(title: "Rows", tiles: [
            PageTile(field: "a"),                // row 1
            PageTile(field: "b", size: .wide),   // does not fit beside a: row 2
            PageTile(field: "c"),                // row 3
            PageTile(field: "d"),                // row 3
            PageTile(field: "e"),                // row 4
        ])

        let upright = page.rows(columns: 2).map { $0.map(\.field) }
        XCTAssertEqual(upright, [["a"], ["b"], ["c", "d"], ["e"]])

        // Sideways there is room for four units.
        let sideways = page.rows(columns: 4).map { $0.map(\.field) }
        XCTAssertEqual(sideways, [["a", "b", "c"], ["d", "e"]])

        for columns in 1...4 {
            let rows = page.rows(columns: columns)
            XCTAssertEqual(rows.flatMap { $0 }, page.tiles, "columns \(columns)")
            for row in rows {
                XCTAssertLessThanOrEqual(row.reduce(0) { $0 + min($1.size.units, columns) }, columns)
                XCTAssertFalse(row.isEmpty)
            }
        }
        XCTAssertEqual(CustomPage(title: "Empty").rows(columns: 2), [])
    }

    func testPackingByUnits() {
        XCTAssertEqual(TilePacking.rows(units: [1, 2, 1, 1, 1], columns: 2), [[0], [1], [2, 3], [4]])
        XCTAssertEqual(TilePacking.rows(units: [1, 2, 1, 1, 1], columns: 4), [[0, 1, 2], [3, 4]])
        XCTAssertEqual(TilePacking.rows(units: [2, 2, 2], columns: 4), [[0, 1], [2]])
        // Wider than the grid, or nonsense: a tile still gets a place.
        XCTAssertEqual(TilePacking.rows(units: [2, 0, 5], columns: 1), [[0], [1], [2]])
        XCTAssertEqual(TilePacking.rows(units: [1, 1], columns: 0), [[0], [1]])
        XCTAssertEqual(TilePacking.rows(units: [], columns: 2), [])
    }

    func testALayoutSurvivesSavingAndLoading() throws {
        var layout = PageLayout.sample
        layout.toggleSize(ofTile: layout.pages[0].tiles[1].id, onPage: layout.pages[0].id)
        layout.toggleKind(ofTile: layout.pages[0].tiles[2].id, onPage: layout.pages[0].id)

        let loaded = try PageLayout(data: layout.encoded())
        XCTAssertEqual(loaded, layout)
        XCTAssertEqual(loaded.version, PageLayout.currentVersion)
    }

    func testANewerOrBrokenSaveIsRefused() throws {
        var newer = PageLayout()
        newer.version = PageLayout.currentVersion + 1
        XCTAssertThrowsError(try PageLayout(data: JSONEncoder().encode(newer)))
        XCTAssertThrowsError(try PageLayout(data: Data("not json".utf8)))
    }

    func testTheSampleOnlyNamesValuesTheAppHas() throws {
        let known = Set(try Rules.bundled().addingStandardFields().fields.map(\.name))
            .union([BoostEstimate.field.name])
        let sample = PageLayout.sample
        XCTAssertEqual(sample.pages.map(\.title),
                       ["Engine", "Transmission", "Trip", "Timers", "Power", "G-force", "Inclinometer", "Map"])
        XCTAssertEqual(sample.pages.compactMap(\.instrument), CustomPage.Instrument.allCases)
        for page in sample.pages where page.isGauges {
            XCTAssertFalse(page.tiles.isEmpty)
            for tile in page.tiles {
                XCTAssertTrue(known.contains(tile.field), tile.field)
            }
        }
    }

    // MARK: Instrument pages

    func testALayoutSavedBeforeInstrumentsLoadsAsGauges() throws {
        // As an earlier version saved it: pages with no instrument key.
        let old = """
        {"pages":[{"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","tiles":[{"field":"rpm","id":"3F2504E0-4F89-11D3-9A0C-0305E82C3302","kind":"graph","size":"wide"}],"title":"Engine"}],"version":1}
        """
        let layout = try PageLayout(data: Data(old.utf8))
        XCTAssertEqual(layout.pages.count, 1)
        XCTAssertNil(layout.pages[0].instrument)
        XCTAssertTrue(layout.pages[0].isGauges)
        XCTAssertEqual(layout.pages[0].tiles.map(\.field), ["rpm"])
        // And a gauge page is saved without the key, so the earlier version still reads it.
        let saved = String(decoding: try layout.encoded(), as: UTF8.self)
        XCTAssertFalse(saved.contains("instrument"))
    }

    func testAnInstrumentThisVersionDoesNotKnowIsKeptAsAPage() throws {
        let newer = """
        {"pages":[{"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","instrument":"altimeter","tiles":[],"title":"Altimeter"},{"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3303","instrument":"map","tiles":[],"title":"Map"}],"version":1}
        """
        let layout = try PageLayout(data: Data(newer.utf8))
        XCTAssertEqual(layout.pages.map(\.title), ["Altimeter", "Map"])
        XCTAssertEqual(layout.pages.map(\.instrument), [nil, .map])
    }

    func testInstrumentPagesAreAddedOnceAndTakeNoTiles() throws {
        var layout = PageLayout()
        let gforce = layout.addInstrumentPage(.gforce)
        XCTAssertEqual(layout.addInstrumentPage(.gforce), gforce)
        XCTAssertEqual(layout.pages.count, 1)
        XCTAssertEqual(layout.pages[0].title, "G-force")
        XCTAssertEqual(layout.instrumentsNotAdded, [.trip, .timers, .power, .inclinometer, .map])

        layout.addTile(field: "rpm", toPage: gforce)
        XCTAssertTrue(layout.pages[0].tiles.isEmpty)

        // A new page of gauges is numbered among the gauge pages only.
        let gauges = layout.addPage()
        XCTAssertEqual(layout.pages.first { $0.id == gauges }?.title, "Page 1")

        let loaded = try PageLayout(data: layout.encoded())
        XCTAssertEqual(loaded, layout)
        layout.removePage(gforce)
        XCTAssertEqual(layout.instrumentsNotAdded.count, CustomPage.Instrument.allCases.count)
    }

    func testPagesMoveAsAListDragsThem() {
        var layout = PageLayout()
        let a = layout.addPage(title: "A")
        let b = layout.addPage(title: "B")
        let trip = layout.addInstrumentPage(.trip)
        let map = layout.addInstrumentPage(.map)
        func order() -> [UUID] { layout.pages.map(\.id) }

        // The first page down to the end.
        layout.movePages(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        XCTAssertEqual(order(), [b, trip, map, a])
        // The last page to the front.
        layout.movePages(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        XCTAssertEqual(order(), [a, b, trip, map])
        // Two pages, down past a third.
        layout.movePages(fromOffsets: IndexSet([0, 1]), toOffset: 3)
        XCTAssertEqual(order(), [trip, a, b, map])
        // Out of range changes nothing.
        layout.movePages(fromOffsets: IndexSet(integer: 9), toOffset: 0)
        XCTAssertEqual(order(), [trip, a, b, map])
    }

    func testTheTripTimersAndPowerPagesWatchWhatTheyAreWorkedOutFrom() {
        XCTAssertEqual(CustomPage.Instrument.trip.watchedFields?.contains("speed"), true)
        XCTAssertEqual(CustomPage.Instrument.power.watchedFields?.contains("power"), true)
        XCTAssertNil(CustomPage.Instrument.gforce.watchedFields)
        XCTAssertNil(CustomPage.Instrument.map.watchedFields)
    }
}
