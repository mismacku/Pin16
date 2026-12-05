import OBDCore
import SwiftUI
import UIKit

/// A friction circle: where the truck's g is now, a fading trace of the last few
/// seconds, and the largest g each way.
///
/// The dot moves the way the truck is accelerating: up when speeding up, down when
/// braking, right in a right-hand turn and left in a left-hand one.
struct GForceView: View {
    @EnvironmentObject private var sensors: SensorHub

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !sensors.isMotionAvailable {
                    Text("This phone has no motion sensors.")
                        .font(.callout)
                        .foregroundStyle(Color.secondary)
                }

                FrictionCircle(reading: sensors.motion, trace: sensors.trace)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 420)

                PeakGrid(peaks: sensors.peaks)

                if !sensors.isZeroed {
                    ZeroHint()
                }

                HStack(spacing: 12) {
                    Button {
                        sensors.zero()
                    } label: {
                        Text("Zero")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        sensors.resetPeaks()
                    } label: {
                        Text("Reset peaks")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .navigationTitle("G-force")
        .onAppear { sensors.begin(.motion) }
        .onDisappear { sensors.end(.motion) }
    }
}

/// Rings at a quarter, a half, three quarters and one g, the trace and the dot.
private struct FrictionCircle: View {
    let reading: MotionReading?
    let trace: [GTrace.Point]

    private static let rings: [Double] = [0.25, 0.5, 0.75, 1.0]
    /// The farthest the dot goes from the middle, in g; beyond, it stays on the edge.
    private static let reach = 1.15

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // One g, leaving room for the dot beyond it.
            let radius = min(size.width, size.height) / 2 / CGFloat(Self.reach)

            func place(gLong: Double, gLat: Double) -> CGPoint {
                var x = gLat
                var y = gLong
                let length = (x * x + y * y).squareRoot()
                if length > Self.reach {
                    x *= Self.reach / length
                    y *= Self.reach / length
                }
                return CGPoint(x: center.x + CGFloat(x) * radius, y: center.y - CGFloat(y) * radius)
            }

            var cross = Path()
            cross.move(to: CGPoint(x: center.x - radius, y: center.y))
            cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
            cross.move(to: CGPoint(x: center.x, y: center.y - radius))
            cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
            context.stroke(cross, with: .color(Color.secondary.opacity(0.4)), lineWidth: 1)

            var labels = context
            labels.opacity = 0.6
            for ring in Self.rings {
                let r = radius * CGFloat(ring)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                let weight: CGFloat = ring == 1.0 ? 2 : 1
                context.stroke(Path(ellipseIn: rect), with: .color(Color.secondary.opacity(0.6)), lineWidth: weight)
                labels.draw(
                    Text(String(format: "%.2g", ring)).font(.caption2),
                    at: CGPoint(x: center.x + 4, y: center.y - r - 2),
                    anchor: .bottomLeading
                )
            }

            // The trace, fading with age.
            if let newest = trace.last {
                for (from, to) in zip(trace, trace.dropFirst()) {
                    let age = newest.time - to.time
                    let strength = max(0, 1 - age / 3)
                    var segment = Path()
                    segment.move(to: place(gLong: from.gLong, gLat: from.gLat))
                    segment.addLine(to: place(gLong: to.gLong, gLat: to.gLat))
                    context.stroke(segment, with: .color(Color.accentColor.opacity(0.7 * strength)), lineWidth: 3)
                }
            }

            if let reading = reading {
                let dot = place(gLong: reading.gLong, gLat: reading.gLat)
                let rect = CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18)
                context.fill(Path(ellipseIn: rect), with: .color(Color.accentColor))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let reading = reading else { return "No motion reading" }
        return String(format: "%.2f g forward, %.2f g to the right", reading.gLong, reading.gLat)
    }
}

/// The largest g each way since the peaks were last reset.
private struct PeakGrid: View {
    let peaks: GPeaks

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                PeakTile(title: "Accelerating", value: peaks.accelerating)
                PeakTile(title: "Braking", value: peaks.braking)
            }
            GridRow {
                PeakTile(title: "Left", value: peaks.left)
                PeakTile(title: "Right", value: peaks.right)
            }
        }
    }
}

private struct PeakTile: View {
    let title: String
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%.2f", value))
                    .font(.title2.monospacedDigit().weight(.semibold))
                Text("g")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Said until the owner has zeroed the phone in the truck.
struct ZeroHint: View {
    var body: some View {
        Text("Not zeroed yet: the phone is taken to stand upright. Park on level ground with the phone in its cradle and tap Zero.")
            .font(.footnote)
            .foregroundStyle(Color.secondary)
            .multilineTextAlignment(.center)
    }
}
