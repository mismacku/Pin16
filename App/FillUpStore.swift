import Combine
import Foundation
import OBDCore

/// The fill-ups the owner has entered, kept between launches, and what the app saw of
/// each tank.
@MainActor
final class FillUpStore: ObservableObject {

    init() {}

    /// Follows the drive computer's distance and fuel from here on, and sets the
    /// settings' fuel correction as fill-ups are entered. The model says what the link
    /// is to: a demo's or a played-back recording's miles are not the truck's.
    func attach(to drive: DriveComputer, settings: AppSettings, model: AppModel) {}
}
