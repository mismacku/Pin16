import Foundation

/// Values the engine computer works out rather than measures, and only while the engine
/// is running.
///
/// The two catalyst temperatures are such a model: the truck has no sensor in the
/// catalysts. With the engine stopped the computer goes on reporting the last figure it
/// had, in its own blocks and in the standard requests alike. Measured at a cold start
/// after a night parked: 562 °C with the key on, then 21 °C three seconds after the engine
/// caught, climbing from there. So a stopped engine's catalyst reading says nothing about
/// the catalysts, and the app leaves it out until the model has restarted.
public enum ModelledValues {

    public static let names: Set<String> = ["cat_temp_1", "cat_temp_2"]

    /// How long the engine has to have been running before the model is believed.
    public static let settlingSeconds = 5.0

    /// Whether the modelled values in one pass's decoded values are current.
    public static func areLive(in values: [String: Double]) -> Bool {
        guard let rpm = values["rpm"], rpm > 0 else { return false }
        if let runtime = values["runtime"] {
            return runtime >= settlingSeconds
        }
        return true
    }

    /// The values with the modelled ones taken out while they are not current.
    public static func withoutStale(_ values: [String: Double]) -> [String: Double] {
        guard !areLive(in: values) else { return values }
        return values.filter { !names.contains($0.key) }
    }
}
