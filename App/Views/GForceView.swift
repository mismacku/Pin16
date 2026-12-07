import OBDCore
import SwiftUI
import UIKit

/// A friction circle as a page of the Dash: where the truck's g is now, a fading trace of
/// the last few seconds, and the largest g each way since the peaks were last reset.
///
/// The dot moves the way the truck is accelerating: up when speeding up, down when
/// braking, right in a right-hand turn and left in a left-hand one. Zero and Reset peaks
/// are in the page's ··· menu. The motion sensors run only while the page is in front.
struct GForceView: View {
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
                Label("Zero G-force", systemImage: "scope")
            }
            Button {
                sensors.resetPeaks()
            } label: {
                Label("Reset peaks", systemImage: "arrow.counterclockwise")
            }
        } upright: {
            upright
        } sideways: {
            sideways
        }
        .usesPhoneSensors(needed)
    }

    private var upright: some View {
        VStack(alignment: .leading, spacing: 12) {
            DashPageTitle(title: "G-force")
            circle
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            PeakGrid(peaks: sensors.peaks, figure: 26)
            hints
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var sideways: some View {
        HStack(alignment: .center, spacing: 20) {
            circle
            VStack(alignment: .leading, spacing: 10) {
                PeakGrid(peaks: sensors.peaks, figure: 24)
                hints
            }
            .frame(maxWidth: 380)
        }
    }

    private var circle: some View {
        FrictionCircle(reading: sensors.motion, trace: sensors.trace)
            .aspectRatio(1, contentMode: .fit)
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

/// Rings at a quarter, a half, three quarters and one g, the trace and the dot, with the
/// four ways named at the ends of the cross.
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
            context.stroke(cross, with: .color(Look.track), lineWidth: 1)

            var labels = context
            labels.opacity = 0.7
            for ring in Self.rings {
                let r = radius * CGFloat(ring)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                let weight: CGFloat = ring == 1.0 ? 2 : 1
                context.stroke(Path(ellipseIn: rect), with: .color(Look.tick), lineWidth: weight)
                // On the diagonal, clear of the four ways' names on the cross.
                let along = r * 0.7071
                labels.draw(
                    Text(String(format: "%.2g", ring)).font(.caption2),
                    at: CGPoint(x: center.x + along + 2, y: center.y - along - 2),
                    anchor: .bottomLeading
                )
            }

            labels.draw(Text("Accelerating").font(.caption2), at: CGPoint(x: center.x, y: center.y - radius + 6), anchor: .top)
            labels.draw(Text("Braking").font(.caption2), at: CGPoint(x: center.x, y: center.y + radius - 6), anchor: .bottom)
            labels.draw(Text("Left").font(.caption2), at: CGPoint(x: center.x - radius + 6, y: center.y - 4), anchor: .bottomLeading)
            labels.draw(Text("Right").font(.caption2), at: CGPoint(x: center.x + radius - 6, y: center.y - 4), anchor: .bottomTrailing)

            // The trace, fading with age.
            if let newest = trace.last {
                for (from, to) in zip(trace, trace.dropFirst()) {
                    let age = newest.time - to.time
                    let strength = max(0, 1 - age / 3)
                    var segment = Path()
                    segment.move(to: place(gLong: from.gLong, gLat: from.gLat))
                    segment.addLine(to: place(gLong: to.gLong, gLat: to.gLat))
                    context.stroke(segment, with: .color(Look.accent.opacity(0.7 * strength)), lineWidth: 3)
                }
            }

            if let reading = reading {
                let dot = place(gLong: reading.gLong, gLat: reading.gLat)
                let rect = CGRect(x: dot.x - 10, y: dot.y - 10, width: 20, height: 20)
                context.fill(Path(ellipseIn: rect), with: .color(Look.accent))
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

/// The largest g each way since the peaks were last reset, two cells to a row.
private struct PeakGrid: View {
    let peaks: GPeaks
    let figure: CGFloat

    private var height: CGFloat {
        DashCellMetrics.height(figure: figure)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DashCellTitle("Peaks")
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                cell("Accelerating", peaks.accelerating)
                cell("Braking", peaks.braking)
            }
            HStack(spacing: 10) {
                cell("Left", peaks.left)
                cell("Right", peaks.right)
            }
        }
    }

    private func cell(_ title: String, _ value: Double) -> some View {
        DashCell(title: title, height: height) {
            CellFigure(text: String(format: "%.2f", value), unit: "g", size: figure)
        }
    }
}

/// Said until the owner has zeroed the phone in the truck.
struct ZeroHint: View {
    var body: some View {
        DashNote("Not zeroed yet: the phone is taken to stand upright. Park on level ground with the phone in its mount, then zero it from the ··· menu.")
    }
}
