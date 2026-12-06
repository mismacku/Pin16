import Combine
import Foundation
import OBDCore

/// The fill-ups the owner has entered, kept between launches, and what the app saw of
/// each tank.
@MainActor
final class FillUpStore: ObservableObject {

    init() {}

    /// Follows the drive computer's distance and fuel from here on, and sets the
    /// settings' fuel correction as fill-ups are entered.
    func attach(to drive: DriveComputer, settings: AppSettings) {}
}
