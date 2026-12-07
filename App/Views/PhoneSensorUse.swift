import SwiftUI

/// Keeps the phone's sensors on while the view it is on is on screen, for the phone
/// values that view shows. The sensors run only while something needs them (see
/// `SensorHub`), so a list or a gauge of GPS speed, altitude, g or tilt asks for them
/// here, and gives them back when it goes away or stops showing them.
@MainActor
private struct PhoneSensorUse: ViewModifier {
    @EnvironmentObject private var sensors: SensorHub

    let needed: Set<SensorHub.Sensor>

    /// What this view has asked for and not yet given back.
    @State private var held: Set<SensorHub.Sensor> = []
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isShown = true
                hold(needed)
            }
            .onDisappear {
                isShown = false
                hold([])
            }
            .onChange(of: needed) { (_: Set<SensorHub.Sensor>, now: Set<SensorHub.Sensor>) in
                if isShown {
                    hold(now)
                }
            }
    }

    /// Asks for what is wanted and not held, and gives back what is held and no longer
    /// wanted, so every `begin` has its `end`.
    private func hold(_ wanted: Set<SensorHub.Sensor>) {
        for sensor in held.subtracting(wanted) {
            sensors.end(sensor)
        }
        for sensor in wanted.subtracting(held) {
            sensors.begin(sensor)
        }
        held = wanted
    }
}

extension View {
    /// Keeps these phone sensors on while this view is on screen.
    func usesPhoneSensors(_ needed: Set<SensorHub.Sensor>) -> some View {
        modifier(PhoneSensorUse(needed: needed))
    }
}
