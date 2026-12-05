import OBDCore
import SwiftUI

/// The latest alarm, across the top of whichever tab is in front. Nothing while there is
/// no alarm; a tap puts it away early.
struct AlarmBanner: View {
    @EnvironmentObject private var alarms: AlarmCenter

    var body: some View {
        VStack(spacing: 0) {
            if let alarm = alarms.current {
                AlarmCard(alarm: alarm)
                    .onTapGesture {
                        alarms.dismiss()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: alarms.current)
    }
}

/// One alarm: a warning sign and the reading, in the colour of its level.
private struct AlarmCard: View {
    let alarm: AlarmCenter.Alarm

    private var isDanger: Bool {
        alarm.level == .danger
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isDanger ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.title3)
            Text(alarm.title)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isDanger ? Color.white : Color.black)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDanger ? Color.red : Color.orange)
        }
        .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(isDanger ? "Danger: \(alarm.title)" : "Caution: \(alarm.title)"))
        .accessibilityHint(Text("Tap to dismiss"))
    }
}
