import OBDCore
import SwiftUI
import UIKit

/// The Dash tab: the built-in Dash first, then the owner's own pages, then a card for
/// adding one. Swipe sideways to move between them.
///
/// Upright, dots along the bottom show where you are, and each page leaves room for
/// them. Turned sideways there is no room to spare, so the dots and the tab bar go and
/// the swipe stays.
struct DashPager: View {
    @EnvironmentObject private var pages: PageStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// 0 is the Dash, 1 the first custom page, and one past the last page the add card.
    /// `RootView` keeps it, so it can tell the link which values are in front.
    @Binding var selection: Int
    /// The page just made with the add card. It opens ready for arranging.
    @State private var newPage: UUID?

    private let startPage: Int
    private let startInEditing: Bool

    init(selection: Binding<Int>, startPage: Int = 0, startInEditing: Bool = false) {
        _selection = selection
        self.startPage = startPage
        self.startInEditing = startInEditing
    }

    private var isSideways: Bool { verticalSizeClass == .compact }

    /// The height kept clear at the bottom of each page for the dots.
    private var dotsRoom: CGFloat { isSideways ? 0 : 36 }

    var body: some View {
        TabView(selection: $selection) {
            DashView()
                .safeAreaPadding(.bottom, dotsRoom)
                .tag(0)

            ForEach(Array(pages.layout.pages.enumerated()), id: \.element.id) { index, page in
                CustomPageView(
                    page: page,
                    startInEditing: page.id == newPage || (startInEditing && index + 1 == startPage)
                )
                .safeAreaPadding(.bottom, dotsRoom)
                .tag(index + 1)
            }

            NewPageCard {
                // The new page takes the card's place in the row, so staying on this
                // position shows it.
                let position = pages.layout.pages.count + 1
                var made: UUID?
                pages.update { made = $0.addPage() }
                newPage = made
                selection = position
            }
            .safeAreaPadding(.bottom, dotsRoom)
            .tag(pages.layout.pages.count + 1)
        }
        .tabViewStyle(.page(indexDisplayMode: isSideways ? .never : .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .toolbar(isSideways ? .hidden : .visible, for: .tabBar)
    }
}

/// The last position in the row: an invitation to make a page.
private struct NewPageCard: View {
    let add: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "plus.rectangle.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(Color.secondary)
                .accessibilityHidden(true)
            Text("Your own page")
                .font(.title3.weight(.semibold))
            Text("Pick the gauges you want to see together and arrange them.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Button("New page", action: add)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
