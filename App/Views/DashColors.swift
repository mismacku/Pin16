import OBDCore
import SwiftUI
import UIKit

/// The Dash's colours that carry a meaning. Each has a light and a dark form, so it stays
/// readable as text on either background.
enum DashColor {

    /// A reading that is high: the tach's upper zone, a warm temperature.
    static let caution = dynamic(light: 0x9A5B00, dark: 0xFFB340)
    /// A reading that is too high: the top of the tach, a hot temperature.
    static let danger = dynamic(light: 0xC4281C, dark: 0xFF6259)
    /// Manifold pressure above atmospheric.
    static let boost = dynamic(light: 0xB25E00, dark: 0xFF9F0A)

    private static let cautionZone = dynamic(light: 0xF3DFB5, dark: 0x5A4212)
    private static let dangerZone = dynamic(light: 0xF4C7C3, dark: 0x6B211C)

    /// The colour for a reading's text, or nil where the reading is normal and keeps its own.
    static func text(for level: GaugeLevel) -> Color? {
        switch level {
        case .normal:
            return nil
        case .caution:
            return caution
        case .danger:
            return danger
        }
    }

    /// The lit part of a tach segment in a zone.
    static func lit(_ zone: GaugeLevel) -> Color {
        text(for: zone) ?? Color.primary
    }

    /// The unlit part of a tach segment: tinted in the upper zones, so they show before
    /// the engine gets there.
    static func unlit(_ zone: GaugeLevel) -> Color {
        switch zone {
        case .normal:
            return Color(uiColor: .tertiarySystemFill)
        case .caution:
            return cautionZone
        case .danger:
            return dangerZone
        }
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            solid(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func solid(_ rgb: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
