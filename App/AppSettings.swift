import Combine
import Foundation
import OBDCore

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
    /// What the accelerator pedal's sensor reads with the foot off it, percent.
    @Published var pedalReleased: Double { didSet { save(pedalReleased, "pedalReleased") } }
    /// What it reads with the pedal on the floor, percent.
    @Published var pedalFloored: Double { didSet { save(pedalFloored, "pedalFloored") } }

    /// How an alarm makes itself known.
    @Published var alarmSound: Bool { didSet { save(alarmSound, "alarmSound") } }
    @Published var alarmVoice: Bool { didSet { save(alarmVoice, "alarmVoice") } }
    @Published var alarmVibration: Bool { didSet { save(alarmVibration, "alarmVibration") } }

    /// Connect to the adapter used last as soon as the app opens.
    @Published var autoConnect: Bool { didSet { save(autoConnect, "autoConnect") } }

    /// Save where the truck went, and how it moved, beside each recording.
    @Published var recordGPS: Bool { didSet { save(recordGPS, "recordGPS") } }
    @Published var recordMotion: Bool { didSet { save(recordMotion, "recordMotion") } }
    /// Write a recording's rows one to each whole pass over its blocks, about one a
    /// second, in place of several a second at the engine block's pace.
    @Published var recordEvenly: Bool { didSet { save(recordEvenly, AppModel.recordEvenlyKey) } }

    /// The owner's gauge limits, by field, where they differ from the starting ones in
    /// `GaugeLimits.defaults`. Every change is stored and handed to `GaugeLimits` at once,
    /// so the Dash's colours and the alarms follow it.
    @Published private(set) var limitOverrides: [String: GaugeLimitSetting] {
        didSet {
            if let data = try? JSONEncoder().encode(limitOverrides) {
                defaults.set(data, forKey: Self.limitsKey)
            }
            GaugeLimits.setOverrides(limitOverrides)
        }
    }

    let defaults: UserDefaults

    private static let limitsKey = "gaugeLimits"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        vehicleWeightPounds = defaults.object(forKey: "vehicleWeightPounds") as? Double ?? 4700
        fuelCorrection = defaults.object(forKey: "fuelCorrection") as? Double ?? 1.0
        pedalReleased = defaults.object(forKey: "pedalReleased") as? Double ?? PedalRange.standard.released
        pedalFloored = defaults.object(forKey: "pedalFloored") as? Double ?? PedalRange.standard.floored
        alarmSound = defaults.object(forKey: "alarmSound") as? Bool ?? true
        alarmVoice = defaults.object(forKey: "alarmVoice") as? Bool ?? false
        alarmVibration = defaults.object(forKey: "alarmVibration") as? Bool ?? true
        autoConnect = defaults.object(forKey: "autoConnect") as? Bool ?? true
        recordGPS = defaults.object(forKey: "recordGPS") as? Bool ?? true
        recordMotion = defaults.object(forKey: "recordMotion") as? Bool ?? true
        recordEvenly = defaults.object(forKey: AppModel.recordEvenlyKey) as? Bool ?? false

        var stored: [String: GaugeLimitSetting] = [:]
        if let data = defaults.data(forKey: Self.limitsKey),
           let decoded = try? JSONDecoder().decode([String: GaugeLimitSetting].self, from: data) {
            stored = decoded
        }
        limitOverrides = stored
        // The first moment the settings exist, the gauges take the owner's limits.
        GaugeLimits.setOverrides(stored)
    }

    /// A reading's limits as they stand, or nil for a reading that cannot have any.
    func limitSetting(for field: String) -> GaugeLimitSetting? {
        limitOverrides[field] ?? GaugeLimits.defaultSetting(for: field)
    }

    /// Sets a reading's limits. One the same as the starting limits is not kept as a
    /// change, and one with caution not below danger is refused.
    func setLimit(_ setting: GaugeLimitSetting, for field: String) {
        guard let start = GaugeLimits.defaultSetting(for: field), setting.limit.isValid else { return }
        limitOverrides[field] = setting == start ? nil : setting
    }

    /// Puts every reading's limits back to the starting ones.
    func resetLimits() {
        limitOverrides = [:]
    }

    /// The pedal's two readings as the pull finder takes them.
    var pedalRange: PedalRange {
        PedalRange(released: pedalReleased, floored: pedalFloored)
    }

        private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
