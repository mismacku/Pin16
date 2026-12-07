import OBDCore
import SwiftUI

/// The Truck page of Settings: the truck's weight and the fuel correction, which the
/// estimates rest on, and the accelerator pedal's two readings, which a pull is found
/// from.
struct SettingsTruckPage: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            vehicleSection
            pedalSection
        }
        .navigationTitle("Truck")
        .modifier(SettingsNumberKeyboard())
    }

    private var vehicleSection: some View {
        Section {
            SettingsNumberRow(
                label: "Weight",
                unit: "lb",
                value: settings.vehicleWeightPounds,
                range: 2000...12000
            ) { (pounds: Double) in
                settings.vehicleWeightPounds = pounds
            }
            SettingsNumberRow(
                label: "Fuel correction",
                unit: "×",
                value: settings.fuelCorrection,
                range: 0.5...1.5
            ) { (factor: Double) in
                settings.fuelCorrection = factor
            }
        } header: {
            Text("Weight and fuel")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Weight is the truck as driven, with driver and fuel.")
                FillUpSettingsNote()
            }
        }
    }

    private var pedalSection: some View {
        Section {
            PedalRow(label: "Released", stored: settings.pedalReleased, now: model.values["accel_pedal"]) { (reading: Double) in
                settings.pedalReleased = reading
            }
            PedalRow(label: "On the floor", stored: settings.pedalFloored, now: model.values["accel_pedal"]) { (reading: Double) in
                settings.pedalFloored = reading
            }
        } header: {
            Text("Accelerator pedal")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("The pedal's sensor does not read 0 to 100, so a pull is found from how far the pedal is between these two readings. To set them from the truck: key on, engine off, then tap Set with your foot off the pedal, and again with it on the floor.")
                if !settings.pedalRange.isUsable {
                    Text("These two are too close together to use. The usual readings are used until they are set again.")
                        .foregroundStyle(Color.red)
                }
            }
        }
    }
}

/// One of the pedal's two readings: what is stored, and a button that stores what the
/// pedal reads now.
private struct PedalRow: View {
    let label: String
    let stored: Double
    /// The pedal's reading now, or nil while nothing is connected.
    let now: Double?
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                Text("reads " + String(format: "%.1f%%", stored))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 8)
            Button {
                if let now = now {
                    set(now)
                }
            } label: {
                Text(now.map { (reading: Double) in "Set to " + String(format: "%.1f%%", reading) } ?? "Connect to set")
                    .monospacedDigit()
            }
            .buttonStyle(.bordered)
            .disabled(now == nil)
        }
        .frame(minHeight: 44)
    }
}
