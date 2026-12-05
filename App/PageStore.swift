import Combine
import Foundation
import OBDCore

/// The owner's custom pages, kept on the phone between launches.
///
/// Every change goes through `update`, which applies one of `PageLayout`'s operations and
/// saves the result. The pages are only a list of which values to show where: nothing
/// here reaches the adapter or the truck.
@MainActor
final class PageStore: ObservableObject {

    @Published private(set) var layout: PageLayout

    private let defaults: UserDefaults?
    private static let key = "pageLayout"

    /// - Parameter sample: show a filled-in layout and save nothing. For screenshots.
    init(sample: Bool = false, defaults: UserDefaults = .standard) {
        if sample {
            self.defaults = nil
            layout = PageLayout.sample
        } else if let data = defaults.data(forKey: Self.key), let saved = try? PageLayout(data: data) {
            self.defaults = defaults
            layout = saved
        } else {
            self.defaults = defaults
            layout = PageLayout()
        }
    }

    /// Changes the pages and saves them.
    func update(_ change: (inout PageLayout) -> Void) {
        var changed = layout
        change(&changed)
        guard changed != layout else { return }
        layout = changed
        if let defaults = defaults, let data = try? changed.encoded() {
            defaults.set(data, forKey: Self.key)
        }
    }
}
