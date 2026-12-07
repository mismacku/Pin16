import OBDCore
import SwiftUI
import UIKit

/// The Dash tab: the built-in Dash first, then the owner's pages (his own gauges, or the
/// app's instruments), then a card for adding one. Swipe sideways to move between them.
///
/// Upright, dots along the bottom show where you are, and each page leaves room for
/// them. Turned sideways there is no room to spare, so the dots and the tab bar go and
/// the swipe stays.
///
/// Every page has the same ··· menu, whose Edit pages opens the sheet kept here
/// (`DashPagesSheet`). Only the page in front runs the phone's sensors.
struct DashPager: View {
    @EnvironmentObject private var pages: PageStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// 0 is the Dash, 1 the first of the owner's pages, and one past the last page the
    /// add card. `RootView` keeps it, so it can tell the link which values are in front.
    @Binding var selection: Int
    /// The page just made with the add card or the Edit pages sheet. It opens ready for
    /// choosing its gauges.
    @State private var newPage: UUID?
    @State private var isEditingPages: Bool

    private let startPage: Int
    private let startInEditing: Bool

    /// - Parameters:
    ///   - startPage: the position the tab opened on (`-page`), for `startInEditing`.
    ///   - startInEditing: open that page, if it is a page of gauges, ready for editing
    ///     (`-edit`).
    ///   - startEditingPages: open the Edit pages sheet at once (`-pages`).
    init(selection: Binding<Int>, startPage: Int = 0, startInEditing: Bool = false, startEditingPages: Bool = false) {
        _selection = selection
        self.startPage = startPage
        self.startInEditing = startInEditing
        _isEditingPages = State(initialValue: startEditingPages)
    }

    private var isSideways: Bool { verticalSizeClass == .compact }

    /// The height kept clear at the bottom of each page for the dots.
    private var dotsRoom: CGFloat { isSideways ? 0 : 36 }

    /// The add card's position, one past the last page.
    private var endPosition: Int { pages.layout.pages.count + 1 }

    var body: some View {
        TabView(selection: $selection) {
            DashView()
                .safeAreaPadding(.bottom, dotsRoom)
                .tag(0)

            ForEach(Array(pages.layout.pages.enumerated()), id: \.element.id) { index, page in
                pageView(page, at: index + 1)
                    .safeAreaPadding(.bottom, dotsRoom)
                    .tag(index + 1)
            }

            NewPageCard(addGauges: addGaugesPage, addInstrument: addInstrumentPage)
                .safeAreaPadding(.bottom, dotsRoom)
                .tag(endPosition)
        }
        .tabViewStyle(.page(indexDisplayMode: isSideways ? .never : .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .background(Look.background.ignoresSafeArea())
        .toolbar(isSideways ? .hidden : .visible, for: .tabBar)
        .environment(\.dashPagesEditor, DashPagesEditor(open: openEditPages))
        .sheet(isPresented: $isEditingPages) {
            DashPagesSheet(addGauges: addGaugesPage)
                .environmentObject(pages)
        }
        .onChange(of: pages.layout.pages.count) { _, count in
            // A page removed from under the selection: show the add card in its place
            // rather than a position that no longer exists.
            if selection > count + 1 {
                selection = count + 1
            }
        }
    }

    /// One of the owner's pages, at its position in the row.
    @ViewBuilder
    private func pageView(_ page: CustomPage, at position: Int) -> some View {
        if let instrument = page.instrument {
            DashInstrumentPage(instrument: instrument, isFront: selection == position)
        } else {
            CustomPageView(
                page: page,
                isFront: selection == position,
                startInEditing: page.id == newPage || (startInEditing && position == startPage)
            )
        }
    }

    private func openEditPages() {
        isEditingPages = true
    }

    /// Adds an empty page of gauges and shows it, ready for choosing them. The new page
    /// takes the add card's place in the row, so that position shows it.
    private func addGaugesPage() {
        let position = endPosition
        var made: UUID?
        pages.update { made = $0.addPage() }
        newPage = made
        selection = position
    }

    /// Adds an instrument's page and shows it.
    private func addInstrumentPage(_ instrument: CustomPage.Instrument) {
        let position = endPosition
        pages.update { (layout: inout PageLayout) in
            _ = layout.addInstrumentPage(instrument)
        }
        selection = position
    }
}

/// The last position in the row: the way in to adding a page, either one of the owner's
/// own gauges or one of the instruments not yet on the Dash, and to the Edit pages sheet.
private struct NewPageCard: View {
    @EnvironmentObject private var pages: PageStore
    @Environment(\.dashPagesEditor) private var pagesEditor

    let addGauges: () -> Void
    let addInstrument: (CustomPage.Instrument) -> Void

    var body: some View {
        DashPageFrame {
            EmptyView()
        } upright: {
            ScrollView {
                VStack(spacing: 20) {
                    invitation
                    choices
                }
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        } sideways: {
            HStack(alignment: .center, spacing: 24) {
                invitation
                    .frame(maxWidth: 300)
                ScrollView {
                    choices
                        .padding(.vertical, 8)
                }
                .frame(maxWidth: 420)
            }
        }
    }

    private var invitation: some View {
        VStack(spacing: 12) {
            Image(systemName: "plus.rectangle.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(Color.secondary)
                .accessibilityHidden(true)
            Text("Add a page")
                .font(.title3.weight(.semibold))
            Text("Gauges you pick and arrange yourself, or one of the app's instruments.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var choices: some View {
        VStack(spacing: 12) {
            Button(action: addGauges) {
                Label("Page of gauges", systemImage: "square.grid.2x2")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)

            if !pages.layout.instrumentsNotAdded.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(pages.layout.instrumentsNotAdded, id: \.self) { (instrument: CustomPage.Instrument) in
                        Button {
                            addInstrument(instrument)
                        } label: {
                            Label(instrument.title, systemImage: instrument.symbol)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            if let editor = pagesEditor {
                Button("Edit pages") {
                    editor.open()
                }
                .frame(minHeight: 44)
            }
        }
    }
}
