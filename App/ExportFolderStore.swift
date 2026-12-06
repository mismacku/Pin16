import Combine
import Foundation
import OBDCore

/// Copies finished recordings to a folder the owner has chosen, such as one in iCloud
/// Drive.
@MainActor
final class ExportFolderStore: ObservableObject {

    func attach(to model: AppModel, recordings: RecordingStore) {
    }

    /// Copies whatever the chosen folder still lacks. Safe to call often.
    func sync() {
    }
}
