import OBDCore
import SwiftUI
import UIKit

/// The owner's settings: gauge limits, how alarms are made known, the truck, recording
/// and connecting. It is pushed onto the navigation stack of the screen that opens it, so
/// it has none of its own. Every change is kept at once; there is nothing to save.
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollViewReader { (proxy: ScrollViewProxy) in
            form
                .onAppear {
                    // A launch argument opens Settings at one of its sections, so a
                    // screenshot can show what is below the first screenful.
                    guard let anchor = LaunchOptions().settingsSection else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        proxy.scrollTo(anchor, anchor: .top)
                    }
                }
        }
    }

    private var form: some View {
        Form {
            Section {
                ForEach(GaugeLimits.fields, id: \.self) { (name: String) in
                    LimitRow(name: name, title: title(of: name), unit: unit(of: name))
                }
                Button("Reset to defaults", role: .destructive) {
                    settings.resetLimits()
                }
                .frame(minHeight: 44)
                .disabled(settings.limitOverrides.isEmpty)
            } header: {
                Text("Limits")
            } footer: {
                Text("A reading turns amber at caution and red at danger, and the alarms go off at each. In the units the screen shows.")
            }

            Section {
                Toggle("Sound", isOn: $settings.alarmSound)
                    .frame(minHeight: 44)
                Toggle("Voice", isOn: $settings.alarmVoice)
                    .frame(minHeight: 44)
                Toggle("Vibration", isOn: $settings.alarmVibration)
                    .frame(minHeight: 44)
            } header: {
                Text("Alarms")
            } footer: {
                Text("A recording being played back shows its alarms but makes no sound, voice or vibration.")
            }

            Section {
                NumberRow(
                    label: "Weight",
                    unit: "lb",
                    value: settings.vehicleWeightPounds,
                    range: 2000...12000
                ) { (pounds: Double) in
                    settings.vehicleWeightPounds = pounds
                }
                NumberRow(
                    label: "Fuel correction",
                    unit: "×",
                    value: settings.fuelCorrection,
                    range: 0.5...1.5
                ) { (factor: Double) in
                    settings.fuelCorrection = factor
                }
            } header: {
                Text("Vehicle")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight is the truck as driven, with driver and fuel.")
                    FillUpSettingsNote()
                }
            }

            Section {
                PedalRow(label: "Released", stored: settings.pedalReleased, now: model.values["accel_pedal"]) { (reading: Double) in
                    settings.pedalReleased = reading
                }
                .id(SettingsAnchor.pedal)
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

            Section {
                Toggle("Save the GPS track", isOn: $settings.recordGPS)
                    .frame(minHeight: 44)
                Toggle("Save motion", isOn: $settings.recordMotion)
                    .frame(minHeight: 44)
                Toggle("Read every block equally", isOn: $settings.recordEvenly)
                    .frame(minHeight: 44)
            } header: {
                Text("Recording")
            } footer: {
                Text("Saved beside each recording: where the truck went, and how it moved. A recording saves the engine's values about seven times a second, fuel trims and timing two or three times, and the rest every couple of seconds. Reading every block equally saves them all about once a second instead.")
            }

            ExportFolderSection()

            Section {
                Toggle("Connect automatically", isOn: $settings.autoConnect)
                    .frame(minHeight: 44)
            } header: {
                Text("Connection")
            } footer: {
                Text("Connects to the adapter used last as soon as the app opens.")
            }
        }
        .navigationTitle("Settings")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    _ = UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                    )
                }
            }
        }
    }

    private func field(named name: String) -> Field? {
        model.fields.first { $0.name == name }
    }

    private func title(of name: String) -> String {
        field(named: name).map { Presentation.title(for: $0) } ?? name
    }

    /// The unit the screen shows the reading in, which the limits are set in.
    private func unit(of name: String) -> String {
        guard let field = field(named: name) else { return "" }
        return ImperialUnits.convert(0, unit: field.unit).unit
    }
}

/// The sections of Settings a launch argument can open it at (`-settings pedal`). Each is
/// the `id` of the first row of its section.
enum SettingsAnchor {
    static let pedal = "pedal"
    static let export = "export"
}

/// One reading's limits: a switch, and while it is on, caution and danger. A pair is
/// only kept once caution is below danger; until then the row says what is wrong.
private struct LimitRow: View {
    @EnvironmentObject private var settings: AppSettings

    let name: String
    let title: String
    let unit: String

    @State private var caution = ""
    @State private var danger = ""

    private var setting: GaugeLimitSetting? {
        settings.limitSetting(for: name)
    }

    private var isOn: Binding<Bool> {
        Binding<Bool>(
            get: { settings.limitSetting(for: name)?.isOn ?? false },
            set: { (on: Bool) in
                guard var changed = settings.limitSetting(for: name) else { return }
                changed.isOn = on
                settings.setLimit(changed, for: name)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(title, isOn: isOn)
                .frame(minHeight: 44)
            if setting?.isOn == true {
                EntryField(label: "Caution", unit: unit, text: $caution)
                EntryField(label: "Danger", unit: unit, text: $danger)
                if let problem = NumberEntry.limitProblem(caution: caution, danger: danger) {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Color.red)
                }
            }
        }
        .onAppear {
            show(setting)
        }
        .onChange(of: setting) { (_: GaugeLimitSetting?, new: GaugeLimitSetting?) in
            show(new)
        }
        .onChange(of: caution) { (_: String, _: String) in
            keep()
        }
        .onChange(of: danger) { (_: String, _: String) in
            keep()
        }
    }

    /// Fills the fields from the stored limits, leaving alone any that already say the
    /// same, so typing "220." is not rewritten under the owner's thumb.
    private func show(_ stored: GaugeLimitSetting?) {
        guard let stored = stored else { return }
        if NumberEntry.parse(caution) != stored.caution {
            caution = NumberEntry.text(stored.caution)
        }
        if NumberEntry.parse(danger) != stored.danger {
            danger = NumberEntry.text(stored.danger)
        }
    }

    /// Keeps what was typed, if it makes a usable pair.
    private func keep() {
        guard NumberEntry.limitProblem(caution: caution, danger: danger) == nil,
              let low = NumberEntry.parse(caution),
              let high = NumberEntry.parse(danger),
              var changed = setting,
              changed.caution != low || changed.danger != high else { return }
        changed.caution = low
        changed.danger = high
        settings.setLimit(changed, for: name)
    }
}

/// A number setting typed in, kept once it is a number within `range`.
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

private struct NumberRow: View {
    let label: String
    let unit: String
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    @State private var text = ""

    private var typed: Double? {
        guard let number = NumberEntry.parse(text), range.contains(number) else { return nil }
        return number
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EntryField(label: label, unit: unit, text: $text)
            if typed == nil {
                Text("Enter a number from \(NumberEntry.text(range.lowerBound)) to \(NumberEntry.text(range.upperBound)).")
                    .font(.footnote)
                    .foregroundStyle(Color.red)
            }
        }
        .onAppear {
            text = NumberEntry.text(value)
        }
        .onChange(of: text) { (_: String, _: String) in
            if let number = typed, number != value {
                set(number)
            }
        }
    }
}

/// A label, a number field and its unit, on one line.
private struct EntryField: View {
    let label: String
    let unit: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
            Spacer(minLength: 8)
            TextField(label, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            Text(unit)
                .foregroundStyle(Color.secondary)
                .frame(minWidth: 36, alignment: .leading)
        }
        .frame(minHeight: 44)
    }
}
