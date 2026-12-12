import Foundation

/// How a reading stands against its limits.
public enum GaugeLevel: Int, Comparable, Sendable {
    case normal
    case caution
    case danger

    public static func < (lhs: GaugeLevel, rhs: GaugeLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Where a reading starts to count as high, and as too high, in the units the screen
/// shows (rpm, °F, psi).
public struct GaugeLimit: Codable, Equatable, Sendable {
    public let caution: Double
    public let danger: Double

    public init(caution: Double, danger: Double) {
        self.caution = caution
        self.danger = danger
    }

    public func level(_ shown: Double) -> GaugeLevel {
        if shown >= danger { return .danger }
        if shown >= caution { return .caution }
        return .normal
    }

    /// A limit can only be used if caution comes before danger.
    public var isValid: Bool {
        caution.isFinite && danger.isFinite && caution < danger
    }
}

/// One reading's limits as the owner has them: the two values, and whether they are in
/// use at all. Kept between launches, so it is `Codable`.
public struct GaugeLimitSetting: Codable, Equatable, Sendable {
    public var caution: Double
    public var danger: Double
    public var isOn: Bool

    public init(caution: Double, danger: Double, isOn: Bool) {
        self.caution = caution
        self.danger = danger
        self.isOn = isOn
    }

    public init(_ limit: GaugeLimit, isOn: Bool) {
        self.init(caution: limit.caution, danger: limit.danger, isOn: isOn)
    }

    public var limit: GaugeLimit {
        GaugeLimit(caution: caution, danger: danger)
    }
}

/// The limits the Dash colours its readings by and the alarms go off at. They change how
/// a reading is drawn and when the phone speaks up, and nothing else.
///
/// These are the owner's to set. The starting values live here, in `defaults`; the
/// owner's changes are kept by the app and handed in with `setOverrides`, at launch and
/// on every change. The starting values are for the 2012 Tacoma V6 with the A750F
/// automatic: the tachometer's red zone begins at 5,500 rpm; transmission fluid runs near
/// 165 to 185 °F and up to about 220 °F towing; the coolant figures are common practice,
/// not Toyota's. Intake air is read ahead of any supercharger, so it is close to the air
/// under the hood: 150 °F is heat soak well past a hot day's idle. Boost is only an
/// estimate (see `BoostEstimate`), so its limits start off, ready for the owner to set
/// to their own setup.
public enum GaugeLimits {

    /// The starting limits, by field, in the order the settings list them.
    public static let defaults: [(field: String, setting: GaugeLimitSetting)] = [
        ("rpm", GaugeLimitSetting(caution: 5000, danger: 5500, isOn: true)),
        ("coolant", GaugeLimitSetting(caution: 220, danger: 240, isOn: true)),
        ("atf_temp", GaugeLimitSetting(caution: 220, danger: 250, isOn: true)),
        ("iat", GaugeLimitSetting(caution: 150, danger: 170, isOn: true)),
        ("boost", GaugeLimitSetting(caution: 7.5, danger: 9, isOn: false)),
    ]

    /// The fields that can have limits, in the settings' order.
    public static var fields: [String] {
        defaults.map(\.field)
    }

    /// A field's starting limits, or nil for a field that cannot have any.
    public static func defaultSetting(for field: String) -> GaugeLimitSetting? {
        defaults.first { $0.field == field }?.setting
    }

    /// A field's limits as they stand: the owner's, or else the starting ones.
    public static func setting(for field: String) -> GaugeLimitSetting? {
        store.overrides[field] ?? defaultSetting(for: field)
    }

    /// The limits in use, by field: those switched on. Fields without limits, and those
    /// switched off, have no entry.
    public static var byField: [String: GaugeLimit] {
        let overrides = store.overrides
        var limits: [String: GaugeLimit] = [:]
        for (field, setting) in defaults {
            let current = overrides[field] ?? setting
            if current.isOn {
                limits[field] = current.limit
            }
        }
        return limits
    }

    /// The owner's limits, by field, in place of the starting ones. Replaces whatever was
    /// set before; an empty dictionary goes back to the starting limits. An entry for a
    /// field that cannot have limits, or with caution not below danger, is left out, so a
    /// bad stored value cannot turn a gauge's colours upside down.
    public static func setOverrides(_ overrides: [String: GaugeLimitSetting]) {
        store.overrides = overrides.filter { field, setting in
            defaultSetting(for: field) != nil && setting.limit.isValid
        }
    }

    /// The owner's limits as last set.
    public static var overrides: [String: GaugeLimitSetting] {
        store.overrides
    }

    /// The level of a reading already in the units the screen shows. A field with no
    /// limits, or with its limits switched off, is always normal.
    public static func level(field: String, shown: Double) -> GaugeLevel {
        guard let setting = setting(for: field), setting.isOn else { return .normal }
        return setting.limit.level(shown)
    }

    /// The level of a decoded value, which is in the ECU's units.
    public static func level(for field: Field, value: Double) -> GaugeLevel {
        level(field: field.name, shown: ImperialUnits.convert(value, unit: field.unit).value)
    }

    private static let store = OverrideStore()

    /// The owner's limits, shared by the screens (which draw on the main thread) and
    /// anything else that asks. Every read and write takes the lock, so a change made in
    /// the settings is seen whole or not at all.
    private final class OverrideStore: @unchecked Sendable {
        private let lock = NSLock()
        private var value: [String: GaugeLimitSetting] = [:]

        var overrides: [String: GaugeLimitSetting] {
            get {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
            set {
                lock.lock()
                defer { lock.unlock() }
                value = newValue
            }
        }
    }
}

/// Readings for screenshots that light up what a quiet demo pass leaves dark: high revs,
/// in boost, the converter locked, warm coolant and hot transmission fluid. In the ECU's
/// units, like any decoded pass. The `-sampledrive` launch argument lays them over the
/// demo's values. A real link's readings are never touched.
public enum SampleDrive {

    public static let values: [String: Double] = [
        "rpm": 5300,
        "speed": 113,
        "load": 92,
        "throttle": 81,
        "gear_commanded": 3,
        "gear_bits": 0x10,
        "lockup": 1,
        "coolant": 106,
        "atf_temp": 124,
        "iat": 45,
        // 6.2 psi above atmospheric, in kPa.
        "boost": 42.75,
        // About what `PowerEstimate` makes of that boost at those revs, in hp and lb-ft.
        "power": 208,
        "torque": 206,
    ]
}
