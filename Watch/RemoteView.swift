import OBDCore
import SwiftUI

/// The watch's one screen, used at a glance and with one hand while driving: Mark while
/// a recording is under way, Record when one can be started, and otherwise a line that
/// says what to do on the phone.
struct RemoteView: View {
    @EnvironmentObject private var link: PhoneLink
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = false

    var body: some View {
        VStack(spacing: 6) {
            screen
            if let notice = link.remote.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(Color.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .onAppear {
            // The first time, starting the session asks for the status once it is up.
            if !started {
                started = true
                link.start()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                link.refresh()
            }
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch link.remote.screen {
        case .recording(let started, let marks, let waiting, let canStop):
            RecordingScreen(started: started, marks: marks, waiting: waiting, canStop: canStop)
        case .ready:
            ReadyScreen()
        case .message(let text):
            MessageScreen(text: text)
        }
    }
}

/// A recording under way: Mark is the screen, Stop is small and asks first.
private struct RecordingScreen: View {
    @EnvironmentObject private var link: PhoneLink
    let started: Date
    let marks: Int
    let waiting: Int
    let canStop: Bool
    @State private var askingToStop = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text(started, style: .timer)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Color.red)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if canStop {
                    StopButton(asking: $askingToStop)
                }
            }
            .accessibilityElement(children: .contain)
            MarkButton(marks: marks)
            if waiting > 0 {
                Text(waiting == 1 ? "1 mark waiting for the phone" : "\(waiting) marks waiting for the phone")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .confirmationDialog("Stop recording?", isPresented: $askingToStop, titleVisibility: .visible) {
            Button("Stop", role: .destructive) {
                link.stopRecording()
            }
            Button("Keep recording", role: .cancel) {}
        }
    }
}

/// The large Mark button, with the count of marks under the word. On watchOS 11 and
/// later it is also the double-tap target, so a mark needs no touch.
private struct MarkButton: View {
    @EnvironmentObject private var link: PhoneLink
    let marks: Int

    var body: some View {
        Button {
            link.mark()
        } label: {
            VStack(spacing: 2) {
                Text("MARK")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text(marks == 1 ? "1 mark" : "\(marks) marks")
                    .font(.headline)
                    .monospacedDigit()
            }
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .modifier(PrimaryActionShortcut())
        .accessibilityLabel("Mark")
        .accessibilityValue(marks == 1 ? "1 mark" : "\(marks) marks")
    }
}

/// Makes a button the double-tap target where the watch has one.
private struct PrimaryActionShortcut: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(watchOS 11.0, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}

/// Small and out of the way: a stray touch only asks the question.
private struct StopButton: View {
    @EnvironmentObject private var link: PhoneLink
    @Binding var asking: Bool

    var body: some View {
        Button {
            asking = true
        } label: {
            Image(systemName: "stop.fill")
                .font(.footnote)
                .foregroundStyle(Color.white)
                .frame(width: 32, height: 26)
                .background(Color.gray.opacity(0.35), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(link.busy)
        .accessibilityLabel("Stop recording")
    }
}

/// Connected and not recording: one large Record button.
private struct ReadyScreen: View {
    @EnvironmentObject private var link: PhoneLink

    var body: some View {
        Button {
            link.startRecording()
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 36, height: 36)
                Text(link.busy ? "Starting…" : "Record")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.gray.opacity(0.25), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(link.busy)
        .accessibilityLabel("Start recording")
    }
}

/// Nothing to do from the wrist: what to do on the phone, and no buttons.
private struct MessageScreen: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
