import CoreMotion
import Foundation
import OBDCore

/// Core Motion's device motion, twenty times a second, on the main queue.
///
/// Gravity and user acceleration come in the phone's own frame, in g, and are handed on
/// as plain vectors with Core Motion's timestamp (seconds on a steady clock).
final class MotionFeed {

    typealias Sample = (_ gravity: Vector3, _ userAcceleration: Vector3, _ timestamp: TimeInterval) -> Void

    var onSample: Sample?

    private let manager = CMMotionManager()

    static let updatesPerSecond = 20.0

    /// False on a phone without the sensors, and in the Simulator.
    var isAvailable: Bool {
        manager.isDeviceMotionAvailable
    }

    var isRunning: Bool {
        manager.isDeviceMotionActive
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / Self.updatesPerSecond
        manager.startDeviceMotionUpdates(to: OperationQueue.main) { [weak self] (motion: CMDeviceMotion?, error: Error?) in
            guard let self = self, let motion = motion else { return }
            let gravity = Vector3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            let user = Vector3(motion.userAcceleration.x, motion.userAcceleration.y, motion.userAcceleration.z)
            self.onSample?(gravity, user, motion.timestamp)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }
}
