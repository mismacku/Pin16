import ActivityKit
import AppIntents
import OBDCore
import SwiftUI
import WidgetKit

/// The Live Activity of a recording under way: on the Lock Screen, and in the Dynamic
/// Island on phones that have one.
///
/// It only draws what the app sends (`RecordingActivityAttributes`); every figure and
/// word is worked out in the app by `LockScreenStatus`. The extension cannot see the
/// app's `Look` or `DashColor`, so it uses the system's colours, which work on the Lock
/// Screen's own background in light and dark.
struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            RecordingLockScreenView(
                name: context.attributes.name,
                started: context.attributes.started,
                status: context.state.status,
                isStale: context.isStale
            )
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RecordingClockView(name: context.attributes.name, started: context.attributes.started)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveMarkButton(marks: context.state.status.marks)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    RecordingExpandedBottom(status: context.state.status, isStale: context.isStale)
                }
            } compactLeading: {
                RecordingCompactLeading(started: context.attributes.started)
            } compactTrailing: {
                RecordingCompactTrailing(reading: context.state.status.compact)
            } minimal: {
                RecordingDot(size: 10)
            }
            .keylineTint(Color.red)
        }
    }
}

// MARK: Colours

/// A temperature's colour for its level: the system's orange at caution and red at
/// danger. Each past a limit also gets a warning symbol, so colour is never the only sign.
private func levelColor(_ level: GaugeLevel) -> Color {
    switch level {
    case .normal:
        return Color.primary
    case .caution:
        return Color.orange
    case .danger:
        return Color.red
    }
}

/// The marks' colour, as on the app's own Mark button.
private let markTint = Color.purple

/// How long the clock may run. A Live Activity lasts at most eight hours.
private let clockSpan: TimeInterval = 8 * 3600

// MARK: Lock Screen

/// The Lock Screen presentation: an alarm band across the top when one is up, then the
/// recording's clock on the left, the three temperatures in the middle, and Mark on the
/// right.
struct RecordingLockScreenView: View {
    let name: String
    let started: Date
    let status: LockScreenStatus
    let isStale: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let alarm = status.alarm {
                AlarmBand(text: alarm)
            }
            HStack(alignment: .center, spacing: 12) {
                RecordingClockView(name: name, started: started)
                    .frame(width: 92, alignment: .leading)
                VStack(spacing: 4) {
                    TemperatureRow(readings: status.readings, isStale: isStale)
                    if isStale {
                        NotUpdatingLabel()
                    }
                }
                .frame(maxWidth: .infinity)
                LiveMarkButton(marks: status.marks)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }
}

/// A red band with the alarm's words.
struct AlarmBand: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(Color.red)
        .accessibilityElement(children: .combine)
    }
}

/// A red dot, as on the app's recording pill.
struct RecordingDot: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color.red)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The recording's running clock, drawn by the system from the start time, so it keeps
/// going between updates.
struct RecordingClockText: View {
    let started: Date

    var body: some View {
        Text(timerInterval: started...started.addingTimeInterval(clockSpan), countsDown: false)
            .monospacedDigit()
    }
}

/// A red dot, "REC" and the clock, with the recording's name small under them.
struct RecordingClockView: View {
    let name: String
    let started: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RecordingDot(size: 8)
                Text("REC")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.red)
            }
            RecordingClockText(started: started)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(name)
                .font(.caption2)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recording \(name)")
    }
}

/// The three temperatures side by side.
struct TemperatureRow: View {
    let readings: [LockScreenReading]
    let isStale: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(readings) { (reading: LockScreenReading) in
                TemperatureCell(reading: reading)
                    .frame(maxWidth: .infinity)
            }
        }
        .opacity(isStale ? 0.4 : 1)
    }
}

/// One temperature: a small title over a large number, with its unit.
struct TemperatureCell: View {
    let reading: LockScreenReading

    var body: some View {
        VStack(spacing: 1) {
            Text(reading.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
            HStack(spacing: 2) {
                if reading.level != .normal {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                }
                Text(reading.value)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(levelColor(reading.level))
            Text(reading.unit)
                .font(.caption2)
                .foregroundStyle(Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.spoken)
    }
}

/// Said under the figures once they have stopped coming.
struct NotUpdatingLabel: View {
    var body: some View {
        Text("Not updating")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.secondary)
    }
}

/// Marks the moment in the recording (see `MarkIntent`): a flag and the count so far, a
/// quiet purple-tinted button like the app's own, at least 44 points each way.
struct LiveMarkButton: View {
    let marks: Int

    var body: some View {
        Button(intent: MarkIntent()) {
            VStack(spacing: 2) {
                Image(systemName: "flag.fill")
                    .font(.headline)
                Text(String(marks))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(markTint)
            .frame(minWidth: 52, minHeight: 52)
            .background(markTint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(markTint.opacity(0.35), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mark this moment")
        .accessibilityValue(MarkDisplay.count(marks))
    }
}

// MARK: Dynamic Island

/// Compact, beside the camera on the left: the red dot and the clock.
struct RecordingCompactLeading: View {
    let started: Date

    var body: some View {
        HStack(spacing: 4) {
            RecordingDot(size: 8)
            RecordingClockText(started: started)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: 52)
        }
    }
}

/// Compact, beside the camera on the right: the transmission fluid temperature, in its
/// level's colour.
struct RecordingCompactTrailing: View {
    let reading: LockScreenReading?

    var body: some View {
        if let reading = reading {
            HStack(spacing: 2) {
                if reading.level != .normal {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                }
                Text(reading.hasReading ? reading.value + "°" : reading.value)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(levelColor(reading.level))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading.spoken)
        } else {
            RecordingDot(size: 8)
        }
    }
}

/// Expanded, under the clock and Mark: the alarm if one is up, then the temperatures.
struct RecordingExpandedBottom: View {
    let status: LockScreenStatus
    let isStale: Bool

    var body: some View {
        VStack(spacing: 6) {
            if let alarm = status.alarm {
                AlarmBand(text: alarm)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            TemperatureRow(readings: status.readings, isStale: isStale)
            if isStale {
                NotUpdatingLabel()
            }
        }
    }
}
