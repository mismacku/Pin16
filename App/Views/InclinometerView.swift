import OBDCore
import SwiftUI
import UIKit

/// The truck's pitch and roll in degrees, each with a level drawing, from the level set
/// by "Zero". Pitch is positive nose up; roll is positive right side down.
struct InclinometerView: View {
    @EnvironmentObject private var sensors: SensorHub

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !sensors.isMotionAvailable {
                    Text("This phone has no motion sensors.")
                        .font(.callout)
                        .foregroundStyle(Color.secondary)
                }

                LevelCard(
                    title: "Pitch",
                    caption: "Side view, nose to the right",
                    angle: sensors.motion?.pitch,
                    describe: { $0 >= 0 ? "nose up" : "nose down" },
                    // Nose up lifts the right-hand end, which is a turn to the left.
                    turn: { -$0 }
                )
                LevelCard(
                    title: "Roll",
                    caption: "From behind",
                    angle: sensors.motion?.roll,
                    describe: { $0 >= 0 ? "right side down" : "left side down" },
                    // Right side down drops the right-hand end, which is a turn to the right.
                    turn: { $0 }
                )

                if !sensors.isZeroed {
                    ZeroHint()
                }

                Button {
                    sensors.zero()
                } label: {
                    Text("Zero")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .navigationTitle("Inclinometer")
        .onAppear { sensors.begin(.motion) }
        .onDisappear { sensors.end(.motion) }
    }
}

/// One angle: its number, which way it leans, and a bar tilted by it over a level line.
private struct LevelCard: View {
    let title: String
    let caption: String
    let angle: Double?
    /// Which way the truck leans, in words, for an angle.
    let describe: (Double) -> String
    /// The angle the bar is drawn turned by, clockwise, for an angle.
    let turn: (Double) -> Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(angle.map { String(format: "%.1f°", abs($0)) } ?? "--")
                    .font(.largeTitle.monospacedDigit().weight(.semibold))
            }
            HStack {
                Text(caption)
                Spacer()
                if let angle = angle, abs(angle) >= 0.05 {
                    Text(describe(angle))
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.secondary)

            ZStack {
                Rectangle()
                    .fill(Color.secondary.opacity(0.4))
                    .frame(height: 1)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 160, height: 12)
                    .rotationEffect(.degrees(turn(angle ?? 0)))
                Circle()
                    .fill(Color.primary)
                    .frame(width: 8, height: 8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 120)
            .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
