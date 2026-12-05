import Combine
import Foundation

/// The owner's settings, kept between launches.
///
/// Each is a plain value with a default that works before anything is set.
@MainActor
final class AppSettings: ObservableObject {

    /// The truck as driven, with driver and fuel, in pounds. Power worked out from
    /// acceleration is only as good as this.
    @Published var vehicleWeightPounds: Double { didSet { save(vehicleWeightPounds, "vehicleWeightPounds") } }
    /// Multiplies the fuel worked out from airflow, to match what the pump says.
    @Published var fuelCorrection: Double { didSet { save(fuelCorrection, "fuelCorrection") } }

    /// How an alarm makes itself known.
    @Published var alarmSound: Bool { didSet { save(alarmSound, "alarmSound") } }
    @Published var alarmVoice: Bool { didSet { save(alarmVoice, "alarmVoice") } }
    @Published var alarmVibration: Bool { didSet { save(alarmVibration, "alarmVibration") } }

    /// Connect to the adapter used last as soon as the app opens.
    @Published var autoConnect: Bool { didSet { save(autoConnect, "autoConnect") } }

    /// Save where the truck went, and how it moved, beside each recording.
    @Published var recordGPS: Bool { didSet { save(recordGPS, "recordGPS") } }
    @Published var recordMotion: Bool { didSet { save(recordMotion, "recordMotion") } }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        vehicleWeightPounds = defaults.object(forKey: "vehicleWeightPounds") as? Double ?? 4700
        fuelCorrection = defaults.object(forKey: "fuelCorrection") as? Double ?? 1.0
        alarmSound = defaults.object(forKey: "alarmSound") as? Bool ?? true
        alarmVoice = defaults.object(forKey: "alarmVoice") as? Bool ?? false
        alarmVibration = defaults.object(forKey: "alarmVibration") as? Bool ?? true
        autoConnect = defaults.object(forKey: "autoConnect") as? Bool ?? true
        recordGPS = defaults.object(forKey: "recordGPS") as? Bool ?? true
        recordMotion = defaults.object(forKey: "recordMotion") as? Bool ?? true
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
