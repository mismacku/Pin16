import SwiftUI

/// Full-throttle pulls found in the recordings, each with its report, and two of them
/// side by side. With a recording, only that recording's pulls.
///
/// `launch` opens a screen without a tap, for screenshots: "report" is the first pull's
/// report and "compare" is the first two pulls side by side.
struct PullsView: View {
    let recording: Recording?
    let launch: String?

    init(recording: Recording? = nil, launch: String? = nil) {
        self.recording = recording
        self.launch = launch
    }

    var body: some View {
        Text("Pulls")
            .navigationTitle("Pulls")
    }
}
