import CoreLocation
import Foundation

/// The phone's GPS, as fixes handed to `onLocation`.
///
/// Built and used on the main thread, so Core Location calls the delegate there too.
/// When the owner has not allowed location it does nothing: no fixes come, and
/// `onAuthorization` says why, for the screens to show.
final class LocationFeed: NSObject, CLLocationManagerDelegate {

    /// Each new fix, oldest first.
    var onLocation: ((CLLocation) -> Void)?
    /// The owner allowed or refused location, or changed their mind in iOS Settings.
    var onAuthorization: ((CLAuthorizationStatus) -> Void)?

    private let manager = CLLocationManager()
    /// Updates are wanted, whether or not they are allowed yet.
    private(set) var isRunning = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        // Stopped at a light is still part of the drive.
        manager.pausesLocationUpdatesAutomatically = false
    }

    var authorization: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    var isDenied: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    /// Starts updates, asking the owner the first time. Updates begin once allowed.
    func start() {
        isRunning = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            break
        default:
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        isRunning = false
        manager.stopUpdatingLocation()
        setBackground(false)
    }

    /// Keeps fixes coming with the app out of sight. Only for a recording under way: it
    /// needs the `location` background mode, which Info.plist has.
    func setBackground(_ on: Bool) {
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if isRunning, status != .notDetermined, status != .denied, status != .restricted {
            manager.startUpdatingLocation()
        }
        onAuthorization?(status)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            onLocation?(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // A fix that could not be had this time (no sky in a garage) is not worth
        // reporting; Core Location keeps trying. A refusal arrives as an authorization
        // change as well.
    }
}
