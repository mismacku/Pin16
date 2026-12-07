import Combine
import CoreLocation
import Foundation
import OBDCore

/// The phone's own sensors: GPS and motion. Turns them into the values the screens list,
/// the drive's track for the map, the g and tilt for their own screens, and the two files
/// written beside a recording (see TrackLog.swift).
///
/// A sensor runs only while something needs it: a screen that shows it (`begin` and
/// `end`), or a recording under way with its setting on. With nothing needing it, it is
/// off and its values are cleared.
///
/// The signs are those of Motion.swift: g_long positive accelerating and negative
/// braking, g_lat positive in a right-hand turn, pitch positive nose up, roll positive
/// right side down.
@MainActor
final class SensorHub: ObservableObject {

    enum Sensor: Hashable {
        case location
        case motion
    }

    enum LocationAccess: Equatable {
        /// The owner has not been asked yet.
        case notAsked
        case allowed
        /// Refused, or not allowed on this phone.
        case denied
    }

    @Published private(set) var locationAccess: LocationAccess = .notAsked
    /// This drive's track, thinned for drawing. Cleared when a recording starts.
    @Published private(set) var track: [TrackPoint] = []
    /// Metres along this drive's track.
    @Published private(set) var distance = 0.0
    /// The latest GPS speed in mph, nil without a fix that has one.
    @Published private(set) var gpsSpeed: Double?
    /// Smoothed g and tilt, nil while motion is off.
    @Published private(set) var motion: MotionReading?
    /// The g of the last few seconds, oldest first, with Core Motion's timestamps.
    @Published private(set) var trace: [GTrace.Point] = []
    @Published private(set) var peaks = GPeaks()
    /// "Zero" has been done; until then the phone is taken to stand upright.
    @Published private(set) var isZeroed: Bool
    /// What went wrong writing the files beside the recording under way.
    @Published private(set) var problem: String?

    /// False on a phone without motion sensors, and in the Simulator.
    var isMotionAvailable: Bool {
        motionFeed.isAvailable
    }

    /// The fields this hub fills in, as the Data tab lists them. Every value is stored in
    /// the unit it is shown in.
    static let fields: [Field] = [
        sensorField("gps_speed", unit: "mph", note: "phone GPS: ground speed, a check on the speedometer"),
        sensorField("altitude", unit: "ft", note: "phone GPS: height above sea level"),
        sensorField("g_long", unit: "g", note: "phone motion: positive accelerating, negative braking"),
        sensorField("g_lat", unit: "g", note: "phone motion: positive turning right, negative turning left"),
        sensorField("pitch", unit: "deg", note: "phone motion: positive nose up, from the level set by Zero"),
        sensorField("roll", unit: "deg", note: "phone motion: positive right side down, from the level set by Zero"),
    ]

    /// The sensors the named values come from: GPS for speed and altitude, motion for
    /// g and tilt. A screen that lists any of them asks for its sensor while it is shown
    /// (see `usesPhoneSensors`).
    static func sensors(for names: [String]) -> Set<Sensor> {
        var out: Set<Sensor> = []
        for name in names {
            if name == "gps_speed" || name == "altitude" {
                out.insert(.location)
            }
            if name == "g_long" || name == "g_lat" || name == "pitch" || name == "roll" {
                out.insert(.motion)
            }
        }
        return out
    }

    private static let zeroKey = "motionZeroGravity"
    /// Fixes less certain than this, in metres, are written to the file but left off the map.
    private static let mapAccuracyLimit = 50.0
    private static let metresPerSecondToMph = 2.236936292
    private static let metresToFeet = 3.280839895
    /// How often the screens and the model are updated, in seconds.
    private static let publishInterval: TimeInterval = 0.1
    private static let modelInterval: TimeInterval = 0.2

    private let locationFeed = LocationFeed()
    private let motionFeed = MotionFeed()
    private let defaults: UserDefaults

    private weak var model: AppModel?
    private weak var settings: AppSettings?
    private var recordingWatch: AnyCancellable?

    /// How many screens on show need each sensor.
    private var viewers: [Sensor: Int] = [:]

    private var frame: MotionFrame
    private var lastGravity: Vector3?
    private var lastMotionTime: TimeInterval?
    private var smoother = MotionSmoother()
    /// The peaks as they stand; `peaks` catches up a tenth of a second at a time.
    private var heldPeaks = GPeaks()
    private var traceBuffer = GTrace(span: 3)
    private var publishGate = RateGate(interval: publishInterval)
    private var thinner = TrackThinner()

    /// The recording under way, by its CSV, and the files being written beside it.
    private var recordingCSV: URL?
    private var gpsWriter: TrackLogWriter?
    private var motionWriter: TrackLogWriter?
    private var motionRowGate = RateGate(interval: 0.1)

    /// Values waiting to go to the model, sent together at most five times a second.
    private var pendingValues: [String: Double?] = [:]
    private var flushScheduled = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var stored: MotionFrame?
        if let data = defaults.data(forKey: Self.zeroKey),
           let gravity = try? JSONDecoder().decode(Vector3.self, from: data) {
            stored = MotionFrame(gravity: gravity)
        }
        frame = stored ?? .upright
        isZeroed = stored != nil

        // Both feeds call back on the main thread: Core Location on the thread its
        // manager was made on, Core Motion on the main queue it was given.
        locationFeed.onLocation = { [weak self] (location: CLLocation) in
            guard let self = self else { return }
            MainActor.assumeIsolated {
                self.take(location)
            }
        }
        locationFeed.onAuthorization = { [weak self] (status: CLAuthorizationStatus) in
            guard let self = self else { return }
            MainActor.assumeIsolated {
                self.updateLocationAccess(status)
            }
        }
        motionFeed.onSample = { [weak self] (gravity: Vector3, user: Vector3, time: TimeInterval) in
            guard let self = self else { return }
            MainActor.assumeIsolated {
                self.take(gravity: gravity, userAcceleration: user, time: time)
            }
        }
        updateLocationAccess(locationFeed.authorization)
    }

    /// Lists the sensor fields with the model and follows its recordings. A second call
    /// does nothing.
    func attach(to model: AppModel, settings: AppSettings) {
        guard self.model == nil else { return }
        self.model = model
        self.settings = settings
        model.addSensorFields(Self.fields)
        // The model publishes on the main thread.
        recordingWatch = model.$recording.sink { [weak self] (status: AppModel.RecordingStatus?) in
            guard let self = self else { return }
            MainActor.assumeIsolated {
                self.recordingChanged(status)
            }
        }
    }

    // MARK: Who needs what

    /// A screen that shows `sensor` came on. Pair each with `end`.
    func begin(_ sensor: Sensor) {
        viewers[sensor, default: 0] += 1
        updateSensors()
    }

    /// A screen that showed `sensor` went away.
    func end(_ sensor: Sensor) {
        viewers[sensor] = max((viewers[sensor] ?? 0) - 1, 0)
        updateSensors()
    }

    private func isNeeded(_ sensor: Sensor) -> Bool {
        if (viewers[sensor] ?? 0) > 0 {
            return true
        }
        switch sensor {
        case .location:
            return gpsWriter != nil
        case .motion:
            return motionWriter != nil
        }
    }

    private func updateSensors() {
        if isNeeded(.location) {
            if !locationFeed.isRunning {
                locationFeed.start()
            }
            locationFeed.setBackground(gpsWriter != nil)
        } else if locationFeed.isRunning {
            locationFeed.stop()
            gpsSpeed = nil
            send(["gps_speed": nil, "altitude": nil])
        }

        if isNeeded(.motion) {
            if !motionFeed.isRunning {
                motionFeed.start()
            }
        } else if motionFeed.isRunning {
            motionFeed.stop()
            lastMotionTime = nil
            smoother.reset()
            traceBuffer.clear()
            motion = nil
            trace = []
            send(["g_long": nil, "g_lat": nil, "pitch": nil, "roll": nil])
        }
    }

    // MARK: Controls

    /// Takes the phone's position now as level, with the truck parked on level ground,
    /// and keeps it for the next launch. Does nothing before the first motion sample.
    func zero() {
        guard let gravity = lastGravity, let next = MotionFrame(gravity: gravity) else { return }
        frame = next
        isZeroed = true
        if let data = try? JSONEncoder().encode(gravity) {
            defaults.set(data, forKey: Self.zeroKey)
        }
        smoother.reset()
        traceBuffer.clear()
        trace = []
        resetPeaks()
    }

    func resetPeaks() {
        heldPeaks.reset()
        peaks = heldPeaks
    }

    func clearTrack() {
        thinner.clear()
        track = []
        distance = 0
    }

    // MARK: Location

    private func updateLocationAccess(_ status: CLAuthorizationStatus) {
        let access: LocationAccess
        switch status {
        case .notDetermined:
            access = .notAsked
        case .denied, .restricted:
            access = .denied
        default:
            access = .allowed
        }
        if access != locationAccess {
            locationAccess = access
        }
    }

    private func take(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0 else { return }
        let point = TrackPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let speed: Double? = location.speed >= 0 ? location.speed : nil
        let altitude: Double? = location.verticalAccuracy >= 0 ? location.altitude : nil

        if let writer = gpsWriter {
            let fix = GPSFix(
                time: location.timestamp,
                point: point,
                speed: speed,
                course: location.course >= 0 ? location.course : nil,
                altitude: altitude,
                accuracy: location.horizontalAccuracy
            )
            do {
                try writer.write(fix)
            } catch {
                fail(writer, error)
            }
        }

        if location.horizontalAccuracy <= Self.mapAccuracyLimit {
            let before = thinner.distance
            if thinner.add(point) {
                track = thinner.points
            }
            if thinner.distance != before {
                distance = thinner.distance
            }
        }

        let mph = speed.map { $0 * Self.metresPerSecondToMph }
        if mph != gpsSpeed {
            gpsSpeed = mph
        }
        send(["gps_speed": mph, "altitude": altitude.map { $0 * Self.metresToFeet }])
    }

    // MARK: Motion

    private func take(gravity: Vector3, userAcceleration: Vector3, time: TimeInterval) {
        lastGravity = gravity
        let elapsed = lastMotionTime.map { time - $0 } ?? 0
        lastMotionTime = time

        let raw = MotionMath.reading(gravity: gravity, userAcceleration: userAcceleration, frame: frame)
        let reading = smoother.add(raw, elapsed: elapsed)
        heldPeaks.add(gLong: reading.gLong, gLat: reading.gLat)
        traceBuffer.add(gLong: reading.gLong, gLat: reading.gLat, time: time)

        if let writer = motionWriter, motionRowGate.admit(time) {
            do {
                try writer.write(MotionSample(time: Date(), reading: reading))
            } catch {
                fail(writer, error)
            }
        }

        if publishGate.admit(time) {
            motion = reading
            trace = traceBuffer.points
            if heldPeaks != peaks {
                peaks = heldPeaks
            }
            send([
                "g_long": reading.gLong,
                "g_lat": reading.gLat,
                "pitch": reading.pitch,
                "roll": reading.roll,
            ])
        }
    }

    // MARK: Recording

    private func recordingChanged(_ status: AppModel.RecordingStatus?) {
        // The status changes with every row; only a new or ended recording matters here.
        guard status?.csv != recordingCSV else { return }
        closeWriters()
        recordingCSV = status?.csv

        if let status = status {
            problem = nil
            clearTrack()
            resetPeaks()
            motionRowGate.reset()
            if settings?.recordGPS ?? false {
                gpsWriter = open(.gps, beside: status)
            }
            if settings?.recordMotion ?? false {
                motionWriter = open(.motion, beside: status)
            }
        }
        updateSensors()
    }

    private func open(_ kind: TrackLogFormat.Kind, beside status: AppModel.RecordingStatus) -> TrackLogWriter? {
        do {
            return try TrackLogWriter(beside: status.csv, kind: kind, started: status.started)
        } catch {
            problem = "The \(kind.rawValue) file could not be made: \(error.localizedDescription)"
            return nil
        }
    }

    private func closeWriters() {
        gpsWriter?.close()
        motionWriter?.close()
        gpsWriter = nil
        motionWriter = nil
    }

    /// Stops writing a file that failed, says so, and lets its sensor go if nothing else
    /// needs it. The recording itself goes on.
    private func fail(_ writer: TrackLogWriter, _ error: Error) {
        writer.close()
        if writer === gpsWriter {
            gpsWriter = nil
        }
        if writer === motionWriter {
            motionWriter = nil
        }
        problem = "The \(writer.kind.rawValue) file stopped: \(error.localizedDescription)"
        updateSensors()
    }

    // MARK: Values for the model

    /// Queues values for the model and sends them together, at most five times a second,
    /// so that twenty motion samples a second do not redraw every screen twenty times.
    private func send(_ changes: [String: Double?]) {
        for (name, value) in changes {
            pendingValues[name] = .some(value)
        }
        guard !flushScheduled else { return }
        flushScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.modelInterval * 1_000_000_000))
            guard let self = self else { return }
            self.flushScheduled = false
            let changes = self.pendingValues
            self.pendingValues = [:]
            self.model?.setSensorValues(changes)
        }
    }

    private static func sensorField(_ name: String, unit: String, note: String) -> Field {
        // Filled in from the phone, not read from a block: no request, so it never
        // reaches `Rules.polls`.
        Field(name: name, poll: "", byteOffset: 0, unit: unit, note: note)
    }
}
