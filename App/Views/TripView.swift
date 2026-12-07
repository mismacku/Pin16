import OBDCore
import SwiftUI

/// The trip computer as a page of the Dash: fuel economy now, and this drive beside the
/// owner's Trip.
///
/// Fuel is worked out from airflow and lambda (see `FuelEconomy`), so every fuel figure
/// is an estimate and says so. "This drive" starts again at each connection; the Trip
/// runs until it is reset from the page's ··· menu, which asks first, and is kept between
/// launches.
struct TripView: View {
    @EnvironmentObject private var computer: DriveComputer

    @State private var isConfirmingReset = false

    var body: some View {
        DashPageFrame {
            Button(role: .destructive) {
                isConfirmingReset = true
            } label: {
                Label("Reset Trip", systemImage: "arrow.counterclockwise")
            }
        } upright: {
            upright
        } sideways: {
            sideways
        }
        .confirmationDialog("Reset the Trip?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset Trip", role: .destructive) {
                computer.resetTrip()
            }
        } message: {
            Text("Its distance, fuel and times go back to zero. This cannot be undone.")
        }
    }

    // MARK: Layouts

    private var upright: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                DashPageTitle(title: "Trip")
                HStack(spacing: 10) {
                    economyCell(figure: 38)
                    flowCell(figure: 38)
                }
                replayNote
                table(figure: 24)
                notes
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private var sideways: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 10) {
                economyCell(figure: 36)
                flowCell(figure: 28)
                replayNote
                Spacer(minLength: 0)
            }
            .frame(width: 240)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    table(figure: 20)
                    notes
                }
            }
        }
    }

    // MARK: Now

    private func economyCell(figure: CGFloat) -> some View {
        DashCell(title: "Fuel economy est.", height: DashCellMetrics.height(figure: figure)) {
            CellFigure(text: economy.value, unit: economy.unit, size: figure, weight: .bold)
        }
    }

    private func flowCell(figure: CGFloat) -> some View {
        let flow = computer.instant.gallonsPerHour
        return DashCell(title: "Fuel flow est.", height: DashCellMetrics.height(figure: figure)) {
            CellFigure(
                text: DashFigure.number(flow, decimals: 2),
                unit: DashFigure.unit("gal/h", for: flow),
                size: figure
            )
        }
    }

    /// Instant mpg while moving; at a standstill there is no distance, so "Standing".
    private var economy: (value: String, unit: String) {
        if let mpg = computer.instant.mpg {
            let text = DashFigure.number(mpg, decimals: 1)
            return (mpg >= FuelEconomy.instantCap ? text + "+" : text, "mpg")
        }
        if computer.instant.gallonsPerHour != nil {
            return ("Standing", "")
        }
        return (DriveFormat.none, "")
    }

    @ViewBuilder
    private var replayNote: some View {
        if computer.isReplay {
            DashNote("Playing a recording back: it counts toward This drive only, not the Trip.")
        }
    }

    // MARK: This drive and the Trip

    private func table(figure: CGFloat) -> some View {
        let drive = computer.drive
        let trip = computer.trip
        return DashFigureTable(
            columns: ["This drive", "Trip"],
            lines: [
                Self.line("Average est.", drive.averageMPG, trip.averageMPG, decimals: 1, unit: "mpg"),
                Self.line("Distance", drive.miles, trip.miles, decimals: 1, unit: "mi"),
                Self.line("Fuel used est.", drive.gallons, trip.gallons, decimals: 2, unit: "gal"),
                Self.line("Average speed", drive.averageMPH, trip.averageMPH, decimals: 0, unit: "mph"),
                DashTableLine(title: "Moving", figures: [
                    DashTableFigure(value: DriveFormat.clock(drive.movingSeconds)),
                    DashTableFigure(value: DriveFormat.clock(trip.movingSeconds)),
                ]),
                DashTableLine(title: "Idling", figures: [
                    DashTableFigure(value: DriveFormat.clock(drive.idleSeconds)),
                    DashTableFigure(value: DriveFormat.clock(trip.idleSeconds)),
                ]),
                DashTableLine(title: "Since", figures: [
                    DashTableFigure(value: drive.started.formatted(date: .abbreviated, time: .shortened)),
                    DashTableFigure(value: trip.started.formatted(date: .abbreviated, time: .shortened)),
                ], small: true),
            ],
            figure: figure
        )
    }

    private static func line(_ title: String, _ drive: Double?, _ trip: Double?, decimals: Int, unit: String) -> DashTableLine {
        DashTableLine(title: title, figures: [
            DashTableFigure(value: DashFigure.number(drive, decimals: decimals), unit: DashFigure.unit(unit, for: drive)),
            DashTableFigure(value: DashFigure.number(trip, decimals: decimals), unit: DashFigure.unit(unit, for: trip)),
        ])
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            DashNote("This drive starts again each time the app connects.")
            DashNote("The Trip runs until you reset it, and is kept between launches. Fuel is worked out from airflow and the air-fuel sensors; set Fuel correction in Settings › Truck to match the pump.")
        }
    }
}

/// A title and its value on one line, the value in figures that do not jump about as
/// they change. For the lists of figures elsewhere in the app (the fuel trim map).
struct DriveValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
