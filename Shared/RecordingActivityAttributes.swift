import ActivityKit
import Foundation
import OBDCore

/// The Live Activity shown on the Lock Screen and in the Dynamic Island while a recording
/// is under way. Compiled into both the app, which starts, updates and ends it, and the
/// widget extension, which draws it.
///
/// The fixed part is the recording's name and when it started; the clock is drawn from
/// the start by the system, so it runs without updates. What changes is a
/// `LockScreenStatus`, worked out in OBDCore and already in words and imperial units.
/// The two together stay far below the 4 KB the system allows.
struct RecordingActivityAttributes: ActivityAttributes {

    struct ContentState: Codable, Hashable {
        var status: LockScreenStatus
    }

    /// The recording's name, as the Recordings tab lists it.
    let name: String
    /// When the recording started.
    let started: Date
}
