import Combine
import Foundation
import OBDCore

/// Keeps the Lock Screen and the Dynamic Island showing a recording while one is under
/// way: the temperatures, the recording's clock, a Mark button, and an alarm.
@MainActor
final class LockScreenController: ObservableObject {

    init() {}

    /// Follows the model's recording and values, and the alarms, from here on.
    func attach(to model: AppModel, alarms: AlarmCenter) {}
}
