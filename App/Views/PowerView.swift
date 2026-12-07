import OBDCore
import SwiftUI

/// Power and torque as a page of the Dash, worked out two ways, each beside its highest
/// since the peaks were last reset (from the page's ··· menu).
///
/// Engine power comes from the fuel burnt and a typical fuel use per horsepower; wheel
/// power from how fast the truck speeds up, its weight in Settings › Truck, and drag (see
/// `PowerEstimate`). Neither is a dyno reading: both are estimates, and say so.
struct PowerView: View {
    @EnvironmentObject private var computer: DriveComputer

    var body: some View {
        DashPageFrame {
            Button {
                computer.resetPeaks()
            } label: {
                Label("Reset peaks", systemImage: "arrow.counterclockwise")
            }
        } upright: {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DashPageTitle(title: "Power")
                    engineCell(figure: 44)
                    torqueCell(figure: 44)
                    wheelCell(figure: 44)
                    notes
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        } sideways: {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        engineCell(figure: 38)
                        torqueCell(figure: 38)
                        wheelCell(figure: 38)
                    }
                    notes
                }
            }
        }
    }

    private func engineCell(figure: CGFloat) -> some View {
        PowerCell(
            title: "Engine power est.",
            now: computer.instant.engineHorsepower,
            peak: computer.peaks.engineHorsepower,
            unit: "hp",
            figure: figure
        )
    }

    private func torqueCell(figure: CGFloat) -> some View {
        PowerCell(
            title: "Engine torque est.",
            now: computer.instant.torque,
            peak: computer.peaks.torque,
            unit: "lb-ft",
            figure: figure
        )
    }

    private func wheelCell(figure: CGFloat) -> some View {
        PowerCell(
            title: "Wheel power est.",
            now: computer.instant.wheelHorsepower,
            peak: computer.peaks.wheelHorsepower,
            unit: "hp",
            figure: figure
        )
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            DashNote("Wheel power shows only while the truck is speeding up.")
            DashNote("Engine power is the fuel flow divided by a typical fuel use per horsepower, more of it when running rich. Wheel power is the force to speed up, plus drag and rolling, times speed, using the weight in Settings › Truck; it reads low uphill and high downhill. Both are estimates, best compared with each other from run to run.")
        }
    }
}

/// One estimate: the figure now, large, and its peak at the cell's right.
private struct PowerCell: View {
    let title: String
    let now: Double?
    let peak: Double?
    let unit: String
    let figure: CGFloat

    var body: some View {
        DashCell(title: title, trailing: "Peak", height: DashCellMetrics.height(figure: figure)) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                CellFigure(
                    text: DashFigure.number(now, decimals: 0),
                    unit: DashFigure.unit(unit, for: now),
                    size: figure,
                    weight: .bold
                )
                Spacer(minLength: 8)
                CellFigure(
                    text: DashFigure.number(peak, decimals: 0),
                    unit: DashFigure.unit(unit, for: peak),
                    size: (figure * 0.55).rounded()
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("Now " + spoken(now) + ", peak " + spoken(peak))
    }

    private func spoken(_ value: Double?) -> String {
        guard value != nil else { return "none" }
        return DashFigure.number(value, decimals: 0) + " " + unit
    }
}
