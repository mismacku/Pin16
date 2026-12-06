import SwiftUI

/// The fuel trims as a map: engine speed across, load down, and in each cell the average
/// trim the engine computer was applying there. With a recording, that recording's map;
/// without, the map built up across drives (`TrimMapStore`).
struct TrimMapView: View {
    let recording: Recording?

    init(recording: Recording? = nil) {
        self.recording = recording
    }

    var body: some View {
        Text("Fuel trims")
            .navigationTitle("Fuel trims")
    }
}
