import Combine
import Foundation
import OBDCore

/// The fuel trim map built up across drives, kept between launches.
@MainActor
final class TrimMapStore: ObservableObject {

    init() {}

    /// Follows the model's live values from here on.
    func attach(to model: AppModel) {}
}
