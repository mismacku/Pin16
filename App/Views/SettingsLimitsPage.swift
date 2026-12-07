import OBDCore
import SwiftUI

/// The Limits and alarms page of Settings: each gauge's caution and danger, and the ways
/// an alarm is made known.
struct SettingsLimitsPage: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            limitsSection
            alarmsSection
        }
        .navigationTitle("Limits and alarms")
        .modifier(SettingsNumberKeyboard())
    }

    private var limitsSection: some View {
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
    }

    private var alarmsSection: some View {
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
                SettingsEntryField(label: "Caution", unit: unit, text: $caution)
                SettingsEntryField(label: "Danger", unit: unit, text: $danger)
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
