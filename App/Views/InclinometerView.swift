import OBDCore
import SwiftUI
import UIKit

/// The truck's pitch and roll as a page of the Dash: each in degrees, large, with a level
/// drawing, from the level set by Zero inclinometer (in the page's ··· menu). Pitch is positive nose
/// up; roll is positive right side down. The motion sensors run only while the page is
/// in front.
struct InclinometerView: View {
    @EnvironmentObject private var sensors: SensorHub

    private let isFront: Bool

    init(isFront: Bool = true) {
        self.isFront = isFront
    }

    private var needed: Set<SensorHub.Sensor> {
        isFront ? [.motion] : []
    }

    var body: some View {
        DashPageFrame {
            Button {
                sensors.zero()
            } label: {
                Label("Zero inclinometer", systemImage: "scope")
            }
        } upright: {
            VStack(alignment: .leading, spacing: 12) {
                DashPageTitle(title: "Inclinometer")
                pitch(figure: 56)
                roll(figure: 56)
                hints
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        } sideways: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    pitch(figure: 48)
                    roll(figure: 48)
                }
                hints
            }
        }
        .usesPhoneSensors(needed)
    }

    private func pitch(figure: CGFloat) -> some View {
        LevelCard(
            title: "Pitch",
            caption: "Side view, nose to the right",
            angle: sensors.motion?.pitch,
            describe: { (angle: Double) -> String in angle >= 0 ? "nose up" : "nose down" },
            // Nose up lifts the right-hand end, which is a turn to the left.
            turn: { (angle: Double) -> Double in -angle },
            figure: figure
        )
    }

    private func roll(figure: CGFloat) -> some View {
        LevelCard(
            title: "Roll",
            caption: "From behind",
            angle: sensors.motion?.roll,
            describe: { (angle: Double) -> String in angle >= 0 ? "right side down" : "left side down" },
            // Right side down drops the right-hand end, which is a turn to the right.
            turn: { (angle: Double) -> Double in angle },
            figure: figure
        )
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !sensors.isMotionAvailable {
                DashNote("This phone has no motion sensors.")
            }
            if !sensors.isZeroed {
                ZeroHint()
            }
        }
    }
}

/// One angle: its number, large, which way the truck leans, and a bar tilted by it over a
/// level line.
private struct LevelCard: View {
    let title: String
    let caption: String
    let angle: Double?
    /// Which way the truck leans, in words, for an angle.
    let describe: (Double) -> String
    /// The angle the bar is drawn turned by, clockwise, for an angle.
    let turn: (Double) -> Double
    /// The size of the angle's figures.
    let figure: CGFloat

    private var angleText: String {
        angle.map { (value: Double) -> String in String(format: "%.1f°", abs(value)) } ?? "--"
    }

    /// Which way it leans, or nothing while it is level.
    private var leaning: String {
        guard let angle = angle, abs(angle) >= 0.05 else { return "" }
        return describe(angle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                DashCellTitle(title)
                Spacer(minLength: 8)
                Text(leaning)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
            }
            Text(angleText)
                .font(.system(size: figure, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(angle == nil ? Color(uiColor: .tertiaryLabel) : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            level
            Text(caption)
                .font(.footnote)
                .foregroundStyle(Look.dim)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(leaning.isEmpty ? angleText : angleText + ", " + leaning)
    }

    /// The level line, and the bar turned by the angle.
    private var level: some View {
        ZStack {
            Rectangle()
                .fill(Look.track)
                .frame(height: 2)
            Capsule()
                .fill(Look.accent)
                .frame(width: 160, height: 12)
                .rotationEffect(.degrees(turn(angle ?? 0)))
            Circle()
                .fill(Color.primary)
                .frame(width: 8, height: 8)
        }
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}
