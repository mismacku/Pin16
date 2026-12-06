import Combine
import Foundation
import OBDCore

/// Makes each recording's summary (see `DriveSummary`) and keeps them at hand.
@MainActor
final class SummaryStore: ObservableObject {

    func attach(to model: AppModel, recordings: RecordingStore, settings: AppSettings) {
    }

    /// The recording's summary: the one saved beside it, or one made now and saved.
    func summary(for recording: Recording) async -> DriveSummary? {
        nil
    }
}
