import Combine
import Foundation
import OBDCore

/// The fuel trim map built up across drives, kept between launches.
///
/// It follows the model's live values and adds them to the map (see `TrimMap.Feed`), but
/// only while the link is to the truck: the demo adapter's values and a recording being
/// played back are not the truck's, and would put made-up or counted-twice trims in the
/// map. It reads values already read for the screens and sends nothing.
///
/// The map is a JSON file in Application Support, saved once there are ten seconds of
/// new data and when the link drops.
@MainActor
final class TrimMapStore: ObservableObject {

    /// The map built up across drives.
    @Published private(set) var map: TrimMap

    private var feed = TrimMap.Feed()
    private var isTruck = false
    private var unsavedSeconds: TimeInterval = 0
    private var isAttached = false
    private var subscriptions = Set<AnyCancellable>()
    private let file: URL

    /// Seconds of new data after which the map is saved.
    private static let saveSeconds: TimeInterval = 10

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = folder.appendingPathComponent("TrimMap.json")
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(TrimMap.self, from: $0) }
        if let saved = saved {
            map = saved
        } else {
            map = TrimMap(since: Date())
            save()
        }
    }

    /// Follows the model's live values from here on.
    func attach(to model: AppModel) {
        guard !isAttached else { return }
        isAttached = true

        // The publisher sends the new state before the model holds it, so it is read
        // from what is sent.
        model.$link
            .sink { [weak self, weak model] (link: AppModel.LinkState) in
                MainActor.assumeIsolated {
                    self?.linkChanged(link, replaying: model?.replaying != nil)
                }
            }
            .store(in: &subscriptions)

        model.$values
            .sink { [weak self, weak model] (values: [String: Double]) in
                // The model publishes on the main actor, so this runs there.
                MainActor.assumeIsolated {
                    guard let self = self, let model = model else { return }
                    self.take(values, replaying: model.replaying != nil)
                }
            }
            .store(in: &subscriptions)
    }

    /// Empties the map and starts it again from now.
    func reset() {
        map = TrimMap(since: Date())
        feed.reset()
        unsavedSeconds = 0
        save()
    }

    /// Saves what has not been saved, for when the app goes out of sight.
    func saveIfChanged() {
        guard unsavedSeconds > 0 else { return }
        save()
    }

    // MARK: Following the model

    private func linkChanged(_ link: AppModel.LinkState, replaying: Bool) {
        let truck: Bool
        switch link {
        case .connected(let demo):
            truck = !demo && !replaying
        case .disconnected, .connecting, .failed:
            truck = false
        }
        guard truck != isTruck else { return }
        isTruck = truck
        // A new link, or the end of one, starts the feed's clock again, so the gap
        // between is not counted.
        feed.reset()
        if !truck {
            saveIfChanged()
        }
    }

    private func take(_ values: [String: Double], replaying: Bool) {
        guard isTruck, !replaying, !values.isEmpty else { return }
        var updated = map
        let added = feed.take(values, at: Date(), into: &updated)
        guard added > 0 else { return }
        map = updated
        unsavedSeconds += added
        if unsavedSeconds >= Self.saveSeconds {
            save()
        }
    }

    // MARK: Saving

    private func save() {
        unsavedSeconds = 0
        guard let data = try? JSONEncoder().encode(map) else { return }
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
