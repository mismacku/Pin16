import OBDCore
import SwiftUI

/// Power and torque, worked out two ways, with the highest of each since the last reset.
///
/// Engine power comes from the fuel burnt and a typical fuel use per horsepower; wheel
/// power from how fast the truck speeds up, its weight in Settings, and drag (see
/// `PowerEstimate`). Neither is a dyno reading: both are estimates.
struct PowerView: View {
    @EnvironmentObject private var computer: DriveComputer

    var body: some View {
        List {
            Section {
                DriveValueRow(title: "Engine power (est.)", value: horsepower(computer.instant.engineHorsepower))
                DriveValueRow(title: "Engine torque (est.)", value: torque(computer.instant.torque))
                DriveValueRow(title: "Wheel power (est.)", value: horsepower(computer.instant.wheelHorsepower))
            } header: {
                Text("Now")
            } footer: {
                Text("Wheel power shows only while the truck is speeding up.")
            }

            Section {
                DriveValueRow(title: "Engine power (est.)", value: horsepower(computer.peaks.engineHorsepower))
                DriveValueRow(title: "Engine torque (est.)", value: torque(computer.peaks.torque))
                DriveValueRow(title: "Wheel power (est.)", value: horsepower(computer.peaks.wheelHorsepower))
                Button {
                    computer.resetPeaks()
                } label: {
                    Text("Reset peaks")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            } header: {
                Text("Peaks")
            } footer: {
                Text("Engine power is the fuel flow divided by a typical fuel use per horsepower, more of it when running rich. Wheel power is the force to speed up, plus drag and rolling, times speed, using the weight in Settings; it reads low uphill and high downhill. Both are estimates, best compared with each other from run to run.")
            }
        }
        .navigationTitle("Power")
    }

    private func horsepower(_ value: Double?) -> String {
        DriveFormat.value(value, decimals: 0, unit: "hp")
    }

    private func torque(_ value: Double?) -> String {
        DriveFormat.value(value, decimals: 0, unit: "lb-ft")
    }
}
