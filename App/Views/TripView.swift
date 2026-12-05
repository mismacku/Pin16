import OBDCore
import SwiftUI

/// The trip computer: fuel economy now, for this drive, and for the owner's Trip.
///
/// Fuel is worked out from airflow and lambda (see `FuelEconomy`), so every fuel figure
/// is an estimate. "This drive" starts again at each connection; the Trip runs until it
/// is reset here and is kept between launches.
struct TripView: View {
    @EnvironmentObject private var computer: DriveComputer

    @State private var isConfirmingReset = false

    var body: some View {
        List {
            Section {
                DriveValueRow(title: "Fuel economy (est.)", value: instantEconomy)
                DriveValueRow(
                    title: "Fuel flow (est.)",
                    value: DriveFormat.value(computer.instant.gallonsPerHour, decimals: 2, unit: "gal/h")
                )
            } header: {
                Text("Now")
            } footer: {
                if computer.isReplay {
                    Text("Playing a recording back: it counts toward This drive only, not the Trip.")
                }
            }

            Section {
                TripRows(trip: computer.drive)
            } header: {
                Text("This drive")
            } footer: {
                Text("Starts again each time the app connects.")
            }

            Section {
                TripRows(trip: computer.trip)
                Button(role: .destructive) {
                    isConfirmingReset = true
                } label: {
                    Text("Reset Trip")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            } header: {
                Text("Trip")
            } footer: {
                Text("Runs until you reset it, and is kept between launches. Fuel is worked out from airflow and the air-fuel sensors; set Fuel correction in Settings to match the pump.")
            }
        }
        .navigationTitle("Trip")
        .confirmationDialog("Reset the Trip?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset Trip", role: .destructive) {
                computer.resetTrip()
            }
        } message: {
            Text("Its distance, fuel and times go back to zero. This cannot be undone.")
        }
    }

    /// Instant mpg while moving; at a standstill there is no distance, so the flow.
    private var instantEconomy: String {
        if let mpg = computer.instant.mpg {
            let shown = DriveFormat.value(mpg, decimals: 1, unit: "mpg")
            return mpg >= FuelEconomy.instantCap ? shown + "+" : shown
        }
        if computer.instant.gallonsPerHour != nil {
            return "Standing"
        }
        return DriveFormat.none
    }
}

/// One trip's totals.
private struct TripRows: View {
    let trip: TripComputer

    var body: some View {
        DriveValueRow(title: "Average (est.)", value: DriveFormat.value(trip.averageMPG, decimals: 1, unit: "mpg"))
        DriveValueRow(title: "Distance", value: DriveFormat.value(trip.miles, decimals: 1, unit: "mi"))
        DriveValueRow(title: "Fuel used (est.)", value: DriveFormat.value(trip.gallons, decimals: 2, unit: "gal"))
        DriveValueRow(title: "Average speed", value: DriveFormat.value(trip.averageMPH, decimals: 0, unit: "mph"))
        DriveValueRow(title: "Moving", value: DriveFormat.clock(trip.movingSeconds))
        DriveValueRow(title: "Idling", value: DriveFormat.clock(trip.idleSeconds))
        DriveValueRow(title: "Since", value: trip.started.formatted(date: .abbreviated, time: .shortened))
    }
}

/// A title and its value on one line, the value in figures that do not jump about as
/// they change. Shared by the Drive screens.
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
