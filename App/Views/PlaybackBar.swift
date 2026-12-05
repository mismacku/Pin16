import SwiftUI

/// The controls of a recording being played back, in a compact bar that sits above the
/// tab bar on every tab: its name, play and pause, a slider to scrub, the time, the
/// speed and a close button. It shows nothing when nothing is playing.
struct PlaybackBar: View {
    @EnvironmentObject private var playback: PlaybackController

    /// Where the slider's thumb is held while it is being dragged.
    @State private var scrubbing: Double?

    var body: some View {
        if let recording = playback.recording {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    playButton
                    VStack(alignment: .leading, spacing: 1) {
                        Text(recording.name)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        Text(times)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Playing \(recording.name), \(times)")
                    Spacer(minLength: 0)
                    speedMenu
                    Button {
                        playback.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Stop playback")
                }
                Slider(value: scrubBinding, in: 0...max(playback.duration, 0.1), onEditingChanged: { editing in
                    if !editing {
                        scrubbing = nil
                    }
                })
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
                .accessibilityLabel("Position")
            }
            .padding(.horizontal, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
    }

    private var playButton: some View {
        Button {
            if playback.isPaused {
                playback.resume()
            } else {
                playback.pause()
            }
        } label: {
            Image(systemName: playback.isPaused ? "play.fill" : "pause.fill")
                .font(.title3)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(playback.isPaused ? "Play" : "Pause")
    }

    private var speedMenu: some View {
        Menu {
            ForEach(PlaybackController.rates, id: \.self) { (rate: Double) in
                Button {
                    playback.rate = rate
                } label: {
                    if rate == playback.rate {
                        Label(Self.rateText(rate), systemImage: "checkmark")
                    } else {
                        Text(Self.rateText(rate))
                    }
                }
            }
        } label: {
            Text(Self.rateText(playback.rate))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Speed, \(Self.rateText(playback.rate))")
    }

    /// The slider follows the playback, except while a finger holds it.
    private var scrubBinding: Binding<Double> {
        Binding<Double>(
            get: { scrubbing ?? playback.position },
            set: { (value: Double) in
                scrubbing = value
                playback.seek(to: value)
            }
        )
    }

    /// "0:42 / 3:10".
    private var times: String {
        RecordingMark.clock(scrubbing ?? playback.position) + " / " + RecordingMark.clock(playback.duration)
    }

    /// "2×".
    static func rateText(_ rate: Double) -> String {
        "\(Int(rate))×"
    }
}
