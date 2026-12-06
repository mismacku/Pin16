import OBDCore
import SwiftUI
import UIKit

/// The fuel trim map's two colours: one for where the engine computer adds fuel, one for
/// where it takes fuel away. Neither is a warning, so they are not the Dash's caution or
/// danger colours. Each has a light and a dark form, so a cell reads on either
/// background, and the map never rests on colour alone: the selected cell's numbers are
/// written out under it.
enum TrimMapColor {

    /// A positive trim: fuel added because the mixture read lean.
    static let addingFuel = dynamic(light: 0xC2410C, dark: 0xFF8A4C)
    /// A negative trim: fuel taken away because the mixture read rich.
    static let takingFuel = dynamic(light: 0x2F5BD3, dark: 0x7A9CFF)

    /// The colour laid over a cell for its trim; its strength is `TrimMap.strength`.
    static func tint(for percent: Double) -> Color {
        percent >= 0 ? addingFuel : takingFuel
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { (traits: UITraitCollection) -> UIColor in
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
