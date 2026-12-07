import OBDCore
import SwiftUI

/// One recording's page: its drive summary first, then a way to play it back on the
/// gauges and a way in to its charts and details (`RecordingDetailsView`).
///
/// Pushed from the Recordings tab's list, so it has no navigation stack of its own. It
/// reads nothing of the recording itself: the summary card reads or makes the summary,
/// playing reads the recording when asked, and Charts and details reads it for drawing.
struct PlaybackView: View {
    let recording: Recording
    /// Opens Charts and details once the page is up. Only `-details` sets it, for the
    /// recording `-playback` opens.
    let opensDetails: Bool

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackController

    @State private var isAskingToDisconnect = false
    @State private var playFailure: String?
    /// Charts and details, pushed without a tap. Only `opensDetails` sets it.
    @State private var showsDetails = false
    @State private var didOpenDetails = false

    init(recording: Recording, opensDetails: Bool = false) {
        self.recording = recording
        self.opensDetails = opensDetails
    }

    var body: some View {
        List {
            DriveSummaryCard(recording: recording)
            playSection
            detailsSection
        }
        .navigationTitle(recording.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(items: recording.files) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog(
            "Disconnect to play \(recording.name)?",
            isPresented: $isAskingToDisconnect,
            titleVisibility: .visible
        ) {
            Button("Disconnect and play") {
                model.disconnect()
                startPlaying()
            }
        } message: {
            Text(disconnectMessage)
        }
        .navigationDestination(isPresented: $showsDetails) {
            RecordingDetailsView(recording: recording)
        }
        .task {
            await openDetailsAtLaunch()
        }
    }

    // MARK: Sections

    private var playSection: some View {
        Section {
            Button {
                play()
            } label: {
                Label(isThisPlaying ? "Playing on the gauges" : "Play on the gauges", systemImage: "play.circle.fill")
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .disabled(isThisPlaying)

            if let failure = playFailure ?? playback.problem {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(DashColor.danger)
            }
        } footer: {
            Text("Every screen shows the drive as it was recorded, at its own pace. Nothing is sent to the truck while it plays, and nothing can be recorded.")
        }
    }

    private var detailsSection: some View {
        Section {
            NavigationLink {
                RecordingDetailsView(recording: recording)
            } label: {
                Label("Charts and details", systemImage: "chart.xyaxis.line")
                    .frame(minHeight: 44)
            }
        }
    }

    // MARK: Playing

    private var isThisPlaying: Bool {
        playback.recording?.id == recording.id
    }

    private var disconnectMessage: String {
        let link = model.replaying == nil && model.isConnected ? "the live link" : "the link"
        let recordingNote = model.recording == nil ? "" : " The recording under way is stopped and kept."
        return "The gauges show this recording in place of \(link) until playback is closed." + recordingNote
    }

    private func play() {
        playFailure = nil
        if playback.mustDisconnectFirst {
            isAskingToDisconnect = true
        } else {
            startPlaying()
        }
    }

    private func startPlaying() {
        do {
            try playback.play(recording)
        } catch {
            playFailure = error.localizedDescription
        }
    }

    // MARK: Launch

    /// For `-details`: pushes Charts and details once, a moment after this page has been
    /// pushed itself, so the two pushes do not land in the same frame.
    private func openDetailsAtLaunch() async {
        guard opensDetails && !didOpenDetails else { return }
        didOpenDetails = true
        try? await Task.sleep(nanoseconds: 600_000_000)
        showsDetails = true
    }
}
