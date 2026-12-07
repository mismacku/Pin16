import OBDCore
import SwiftUI

/// The Dash's pages in order, to be arranged: the built-in page first, where it always
/// stays, then the owner's pages, which are dragged into order and removed here, and
/// below them what can be added (a page of gauges, and each instrument not yet on the
/// Dash).
///
/// Removing a page of the owner's own gauges asks first, since its arrangement would be
/// lost; an instrument's page holds nothing of his and goes at once, and can be added
/// back from the same list. Renaming a page of gauges is done on the page, while editing
/// it. Every change is one of `PageLayout`'s operations, saved by `PageStore`.
struct DashPagesSheet: View {
    @EnvironmentObject private var pages: PageStore
    @Environment(\.dismiss) private var dismiss

    /// Makes a page of gauges and shows it ready for choosing them. The sheet closes
    /// first, as the gauges are chosen on the page.
    let addGauges: () -> Void

    /// The page of gauges waiting for its removal to be confirmed.
    @State private var doomed: CustomPage?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    BuiltInPageRow()
                    ForEach(pages.layout.pages) { (page: CustomPage) in
                        PageRow(page: page)
                    }
                    .onMove { (offsets: IndexSet, destination: Int) in
                        pages.update { $0.movePages(fromOffsets: offsets, toOffset: destination) }
                    }
                    .onDelete { (offsets: IndexSet) in
                        remove(at: offsets)
                    }
                } header: {
                    Text("On the Dash, in this order")
                } footer: {
                    Text("Removing a page of your own gauges asks first. The Gauges page always stays first.")
                }

                Section {
                    addRows
                } header: {
                    Text("Add")
                }
            }
            // Always arranging: the handles to drag and the buttons to remove show at once.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "Remove \(doomed?.title ?? "this page")?",
                isPresented: isAskingToRemove,
                titleVisibility: .visible
            ) {
                Button("Remove page", role: .destructive) {
                    if let page = doomed {
                        pages.update { $0.removePage(page.id) }
                    }
                    doomed = nil
                }
            } message: {
                Text("Its gauges and how they are arranged are lost. This cannot be undone.")
            }
        }
    }

    @ViewBuilder
    private var addRows: some View {
        Button {
            dismiss()
            addGauges()
        } label: {
            AddRow(title: "Page of gauges", symbol: "square.grid.2x2")
        }
        // A plain button keeps its own tap while the list is arranging.
        .buttonStyle(.borderless)

        ForEach(pages.layout.instrumentsNotAdded, id: \.self) { (instrument: CustomPage.Instrument) in
            Button {
                pages.update { (layout: inout PageLayout) in
                    _ = layout.addInstrumentPage(instrument)
                }
            } label: {
                AddRow(title: instrument.title, symbol: instrument.symbol)
            }
            .buttonStyle(.borderless)
        }
    }

    private var isAskingToRemove: Binding<Bool> {
        Binding(
            get: { doomed != nil },
            set: { (shown: Bool) in
                if !shown {
                    doomed = nil
                }
            }
        )
    }

    /// Removes the instruments' pages among `offsets` at once, and asks about a page of
    /// gauges among them.
    private func remove(at offsets: IndexSet) {
        let all = pages.layout.pages
        let chosen: [CustomPage] = offsets.compactMap { (index: Int) -> CustomPage? in
            all.indices.contains(index) ? all[index] : nil
        }
        let instruments = chosen.filter { (page: CustomPage) -> Bool in !page.isGauges }
        if !instruments.isEmpty {
            pages.update { (layout: inout PageLayout) in
                for page in instruments {
                    layout.removePage(page.id)
                }
            }
        }
        doomed = chosen.first { (page: CustomPage) -> Bool in page.isGauges }
    }
}

/// The built-in page, which cannot be moved or removed.
private struct BuiltInPageRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Label("Gauges", systemImage: "speedometer")
            Spacer(minLength: 8)
            Text("Always first")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// One of the owner's pages: its name and what it is.
private struct PageRow: View {
    let page: CustomPage

    var body: some View {
        HStack(spacing: 12) {
            Label(page.title, systemImage: page.instrument?.symbol ?? "rectangle.grid.2x2")
            Spacer(minLength: 8)
            if page.isGauges {
                Text(gauges)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var gauges: String {
        switch page.tiles.count {
        case 0: return "No gauges"
        case 1: return "1 gauge"
        default: return "\(page.tiles.count) gauges"
        }
    }
}

/// Something that can be added, with a green plus.
private struct AddRow: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.green)
                .accessibilityHidden(true)
            Label(title, systemImage: symbol)
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Add " + title)
    }
}
