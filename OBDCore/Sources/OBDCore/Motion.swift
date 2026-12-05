import Foundation

// The phone's own motion, turned into what the truck is doing.
//
// The phone sits in a cradle at a fixed angle, screen towards the driver. Core Motion
// gives two vectors in the phone's own frame, both in g:
//
// * `gravity`: which way is down, as the phone sees it. Upright in portrait it is
//   (0, -1, 0); flat on its back, screen up, it is (0, 0, -1).
// * `userAcceleration`: the rest of what the accelerometer feels. Core Motion reports
//   it the way the accelerometer does, as the push the phone feels, which points the
//   opposite way to the phone's acceleration (see `MotionMath.feltSign`).
//
// The phone's axes: x to the right of the screen, y to its top, z out of the screen
// towards whoever is looking at it.
//
// "Zero", done while parked on level ground, stores gravity as the phone sees it then.
// From that one vector the truck's own directions are worked out (`MotionFrame`):
//
// * down: the stored gravity;
// * forward: the way the back of the phone faces (the screen's normal, pointing away
//   from the driver, which is -z), made level by removing its part along down. This
//   assumes the screen faces straight back at the driver, as in a dash or windscreen
//   cradle; a phone turned sideways towards a passenger reads part of the cornering as
//   braking or acceleration;
// * right: down crossed with forward.
//
// The signs, the same everywhere in the app and in the files written beside a recording:
//
// * longitudinal g is positive when accelerating forward and negative when braking;
// * lateral g is positive in a right-hand turn (the truck is pushed to the right, the
//   driver is thrown to the left);
// * pitch is positive nose up;
// * roll is positive right side down.

/// A vector of plain doubles.
public struct Vector3: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vector3(0, 0, 0)

    public static func + (a: Vector3, b: Vector3) -> Vector3 {
        Vector3(a.x + b.x, a.y + b.y, a.z + b.z)
    }

    public static func - (a: Vector3, b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }

    public static func * (a: Vector3, k: Double) -> Vector3 {
        Vector3(a.x * k, a.y * k, a.z * k)
    }

    public func dot(_ other: Vector3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    public func cross(_ other: Vector3) -> Vector3 {
        Vector3(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }

    public var length: Double {
        dot(self).squareRoot()
    }

    /// The vector scaled to length 1, or nil if it is too short to have a direction.
    public var normalized: Vector3? {
        let size = length
        guard size > 1e-6, size.isFinite else { return nil }
        return self * (1 / size)
    }
}

/// The truck's own directions, in the phone's frame, from the gravity stored by "Zero".
public struct MotionFrame: Equatable, Sendable {
    public let down: Vector3
    public let forward: Vector3
    public let right: Vector3

    /// The phone upright in portrait, screen towards the driver: what is used until the
    /// owner zeroes it in the truck.
    public static let upright = MotionFrame(gravity: Vector3(0, -1, 0))!

    /// Works the directions out from gravity as the phone sees it with the truck parked
    /// on level ground. Forward is the back of the phone (-z) made level. If the phone
    /// lies nearly flat, so that its back faces the ground, the top of the phone (+y)
    /// made level is taken as forward instead. Nil for a gravity with no direction.
    public init?(gravity: Vector3) {
        guard let down = gravity.normalized else { return nil }
        let back = Vector3(0, 0, -1)
        let top = Vector3(0, 1, 0)
        let levelBack = back - down * back.dot(down)
        let levelTop = top - down * top.dot(down)
        // 0.26 is about 15 degrees from flat.
        let chosen = levelBack.length > 0.26 ? levelBack : levelTop
        guard let forward = chosen.normalized else { return nil }
        self.down = down
        self.forward = forward
        self.right = down.cross(forward)
    }
}

/// What the truck is doing, in the signs set out at the top of this file.
public struct MotionReading: Equatable, Sendable {
    /// g, positive accelerating forward, negative braking.
    public var gLong: Double
    /// g, positive in a right-hand turn.
    public var gLat: Double
    /// Degrees, positive nose up.
    public var pitch: Double
    /// Degrees, positive right side down.
    public var roll: Double

    public init(gLong: Double, gLat: Double, pitch: Double, roll: Double) {
        self.gLong = gLong
        self.gLat = gLat
        self.pitch = pitch
        self.roll = roll
    }
}

public enum MotionMath {

    /// Core Motion's `userAcceleration` is the push the phone feels, the opposite of its
    /// acceleration: a phone dropped in free fall reports +1 g along the gravity it last
    /// saw upwards. Multiplying by this gives the acceleration itself.
    public static let feltSign = -1.0

    /// The truck's g and tilt from one Core Motion sample, both vectors in g in the
    /// phone's frame. The g is measured along the zeroed (level) directions, so a hill
    /// does not show up as acceleration; the tilt is gravity now against gravity at zero.
    public static func reading(gravity: Vector3, userAcceleration: Vector3, frame: MotionFrame) -> MotionReading {
        let acceleration = userAcceleration * feltSign
        let gLong = acceleration.dot(frame.forward)
        let gLat = acceleration.dot(frame.right)

        // Gravity in the truck's directions. Nose up tips gravity backwards; right side
        // down tips it to the right.
        let gForward = gravity.dot(frame.forward)
        let gRight = gravity.dot(frame.right)
        let gDown = gravity.dot(frame.down)
        let pitch = atan2(-gForward, (gRight * gRight + gDown * gDown).squareRoot()) * 180 / .pi
        let roll = atan2(gRight, gDown) * 180 / .pi
        return MotionReading(gLong: gLong, gLat: gLat, pitch: pitch, roll: roll)
    }
}

/// Exponential smoothing with a time constant: after `timeConstant` seconds a step in
/// the input has come about 63% of the way through. Samples may arrive unevenly.
public struct Smoother: Sendable {
    public let timeConstant: TimeInterval
    public private(set) var value: Double?

    public init(timeConstant: TimeInterval) {
        self.timeConstant = timeConstant
    }

    /// Takes a sample `elapsed` seconds after the last one and returns the smoothed value.
    /// The first sample is taken as it is.
    public mutating func add(_ sample: Double, elapsed: TimeInterval) -> Double {
        guard let last = value, timeConstant > 0 else {
            value = sample
            return sample
        }
        let weight = 1 - exp(-max(elapsed, 0) / timeConstant)
        let next = last + (sample - last) * weight
        value = next
        return next
    }

    public mutating func reset() {
        value = nil
    }
}

/// Smooths each part of a reading.
///
/// g is smoothed with a time constant of 0.25 s: enough to take out the engine's and the
/// road's buzz while a hard stop still shows within half a second. Pitch and roll, which
/// change slowly, use 0.5 s.
public struct MotionSmoother: Sendable {
    public static let gTimeConstant: TimeInterval = 0.25
    public static let angleTimeConstant: TimeInterval = 0.5

    private var gLong = Smoother(timeConstant: gTimeConstant)
    private var gLat = Smoother(timeConstant: gTimeConstant)
    private var pitch = Smoother(timeConstant: angleTimeConstant)
    private var roll = Smoother(timeConstant: angleTimeConstant)

    public init() {}

    public mutating func add(_ reading: MotionReading, elapsed: TimeInterval) -> MotionReading {
        MotionReading(
            gLong: gLong.add(reading.gLong, elapsed: elapsed),
            gLat: gLat.add(reading.gLat, elapsed: elapsed),
            pitch: pitch.add(reading.pitch, elapsed: elapsed),
            roll: roll.add(reading.roll, elapsed: elapsed)
        )
    }

    public mutating func reset() {
        self = MotionSmoother()
    }
}

/// The largest g seen each way since the last reset, each as a positive number.
public struct GPeaks: Equatable, Sendable {
    public private(set) var accelerating = 0.0
    public private(set) var braking = 0.0
    public private(set) var left = 0.0
    public private(set) var right = 0.0

    public init() {}

    /// Takes in a reading's g. True if a peak changed.
    @discardableResult
    public mutating func add(gLong: Double, gLat: Double) -> Bool {
        let before = self
        accelerating = max(accelerating, gLong)
        braking = max(braking, -gLong)
        right = max(right, gLat)
        left = max(left, -gLat)
        return self != before
    }

    public mutating func reset() {
        self = GPeaks()
    }
}

/// The g of the last few seconds, oldest first, for the trace on the friction circle.
public struct GTrace: Sendable {
    public struct Point: Equatable, Sendable {
        public let time: TimeInterval
        public let gLong: Double
        public let gLat: Double
    }

    public let span: TimeInterval
    public private(set) var points: [Point] = []

    public init(span: TimeInterval = 3) {
        self.span = span
    }

    /// Adds a point at `time` (seconds on any steady clock) and drops those older than
    /// `span` before it.
    public mutating func add(gLong: Double, gLat: Double, time: TimeInterval) {
        points.append(Point(time: time, gLong: gLong, gLat: gLat))
        let oldest = time - span
        if let keep = points.firstIndex(where: { $0.time >= oldest }), keep > 0 {
            points.removeFirst(keep)
        }
    }

    public mutating func clear() {
        points.removeAll()
    }
}

/// Lets through at most one event per `interval`, keeping to a steady beat when events
/// come a little early or late: 20 samples a second through a 0.1 s gate give 10.
public struct RateGate: Sendable {
    public let interval: TimeInterval
    private var next: TimeInterval?

    public init(interval: TimeInterval) {
        self.interval = interval
    }

    /// True if an event at `time` (seconds on any steady clock) should go through.
    public mutating func admit(_ time: TimeInterval) -> Bool {
        // A fifth of the interval early still counts as on time.
        if let due = next, time < due - interval / 5 {
            return false
        }
        let following = (next ?? time) + interval
        // After a gap, start the beat again from now rather than catching up.
        next = following <= time ? time + interval : following
        return true
    }

    public mutating func reset() {
        next = nil
    }
}
