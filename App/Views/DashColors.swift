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

    fileprivate static func dynamic(light: UInt32, dark: UInt32) -> Color {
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

/// The app's own surfaces and accent: near-black with dark cards and one cool accent at
/// night, the same arrangement on white by day. Colours that carry a meaning (caution,
/// danger, boost) are `DashColor`'s and are never used for decoration.
enum Look {

    /// Behind the Dash and the Data tab.
    static let background = DashColor.dynamic(light: 0xFFFFFF, dark: 0x050607)
    /// A cell, a card, a strip.
    static let card = DashColor.dynamic(light: 0xF0F2F5, dark: 0x14171B)
    /// Titles and units: quieter than a value, still easy to read on a card.
    static let dim = DashColor.dynamic(light: 0x5A626E, dark: 0x9BA3AE)
    /// The lit part of a gauge, the selected tab, anything that can be tapped.
    static let accent = DashColor.dynamic(light: 0x0A7CB8, dark: 0x38C6FF)

    /// The unlit part of a small bar.
    static let track = DashColor.dynamic(light: 0xDCE0E6, dark: 0x262A30)
    /// The unlit part of the tach's arc.
    static let arcTrack = DashColor.dynamic(light: 0xE4E7EC, dark: 0x1D2126)
    /// The tach's tick marks.
    static let tick = DashColor.dynamic(light: 0x9AA2AD, dark: 0x5B626C)
    /// Manifold vacuum on the boost bar: there, and of no concern.
    static let vacuum = DashColor.dynamic(light: 0x7C8591, dark: 0x8A929D)

    /// The pill that says a recording is under way, and the words on it.
    static let recordingFill = DashColor.dynamic(light: 0xFCE4E2, dark: 0x3A1512)
    static let recordingText = DashColor.dynamic(light: 0xB3261E, dark: 0xFF8A80)

    /// The Mark button at rest: a quiet button, so it does not pull the eye from the
    /// gauges, with enough of the marks' colour to be told from the cells around it.
    static let markFill = DashColor.dynamic(light: 0xF1EAFE, dark: 0x191622)
    static let markBorder = DashColor.dynamic(light: 0xD9C8F8, dark: 0x332A47)
    static let markText = DashColor.dynamic(light: 0x4B2A8A, dark: 0xD9C5FF)
    static let markBadge = DashColor.dynamic(light: 0xE2D4FB, dark: 0x2C2441)
}
