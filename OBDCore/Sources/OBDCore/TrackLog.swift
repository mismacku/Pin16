import Foundation

// Where the truck went and how it moved, written beside a recording's CSV:
//
//     <name>.gps.csv
//     time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m
//     2026-12-05T13:40:02.512000-07:00,0.000,12.345678,-98.765432,13.41,271.5,1650.2,4.8
//
//     <name>.motion.csv
//     time,elapsed_s,g_long,g_lat,pitch_deg,roll_deg
//     2026-12-05T13:40:02.512000-07:00,0.000,0.123,-0.045,2.1,-0.4
//
// * `time` and `elapsed_s` as in the capture itself (see `CaptureFormat`): elapsed is
//   seconds since the capture started, three decimals, never decreasing.
// * GPS: one row per location fix, latitude and longitude to six decimals, the rest in
//   the phone's own metric units. A value the phone did not have is an empty cell.
// * Motion: ten rows a second, g to three decimals and degrees to one, in the signs set
//   out in Motion.swift: g_long positive accelerating and negative braking, g_lat
//   positive in a right-hand turn, pitch positive nose up, roll positive right side down.
//   The values are the smoothed ones the screens show (see `MotionSmoother`).
//
// Rows go to disk as they are written, so a drive cut short keeps everything up to then.

/// A point on the map, in degrees.
public struct TrackPoint: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// One location fix, with nil for what the phone did not know.
public struct GPSFix: Equatable, Sendable {
    public var time: Date
    public var point: TrackPoint
    /// m/s.
    public var speed: Double?
    /// Degrees clockwise from true north.
    public var course: Double?
    /// Metres above sea level.
    public var altitude: Double?
    /// Horizontal accuracy, metres.
    public var accuracy: Double?

    public init(time: Date, point: TrackPoint, speed: Double? = nil, course: Double? = nil,
                altitude: Double? = nil, accuracy: Double? = nil) {
        self.time = time
        self.point = point
        self.speed = speed
        self.course = course
        self.altitude = altitude
        self.accuracy = accuracy
    }
}

/// One row of the motion file.
public struct MotionSample: Equatable, Sendable {
    public var time: Date
    public var reading: MotionReading

    public init(time: Date, reading: MotionReading) {
        self.time = time
        self.reading = reading
    }
}

public enum TrackMath {

    /// The mean radius of the Earth, metres.
    public static let earthRadius = 6_371_000.0

    /// The distance between two points along the ground, metres (haversine).
    public static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let radians = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * radians
        let dLon = (b.longitude - a.longitude) * radians
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, h.squareRoot()))
    }

    /// The length of a track, metres.
    public static func length(_ points: [TrackPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// A track cut down for drawing: points closer than `spacing` metres to the last one
    /// kept are dropped, and then, while more than `limit` are left, every other one, so
    /// that a long drive is still drawn whole. The first and last points always stay.
    public static func thinned(_ points: [TrackPoint], spacing: Double = TrackThinner.standardSpacing,
                               limit: Int = TrackThinner.standardLimit) -> [TrackPoint] {
        var thinner = TrackThinner(spacing: spacing, limit: limit)
        for point in points {
            thinner.add(point)
        }
        return thinner.points
    }
}

/// Keeps a thinned copy of a track as it grows, and the distance covered, for the map.
///
/// A fix closer than `spacing` metres to the last point kept is dropped. When more than
/// `limit` points are kept, every other one is dropped and the spacing doubles, so memory
/// and drawing stay bounded however long the drive.
///
/// The distance is counted apart from the drawing, always at the first spacing: a step
/// shorter than that from the last point counted is left until it grows, which keeps the
/// drift of a parked phone out of it without losing the length of a slow, winding road.
public struct TrackThinner: Sendable {
    public static let standardSpacing = 5.0
    public static let standardLimit = 2000

    public private(set) var points: [TrackPoint] = []
    /// Metres along the track.
    public private(set) var distance = 0.0
    /// The spacing in use now: `spacing` to start with, doubling each time the track is
    /// cut down.
    public private(set) var spacing: Double
    public let limit: Int

    private var firstSpacing: Double
    /// The last point the distance was counted to.
    private var counted: TrackPoint?

    public init(spacing: Double = standardSpacing, limit: Int = standardLimit) {
        self.spacing = spacing
        self.firstSpacing = spacing
        self.limit = max(limit, 2)
    }

    /// Adds a point. True if it was kept for drawing.
    @discardableResult
    public mutating func add(_ point: TrackPoint) -> Bool {
        if let from = counted {
            let step = TrackMath.distance(from, point)
            if step >= firstSpacing {
                distance += step
                counted = point
            }
        } else {
            counted = point
        }

        if let last = points.last, TrackMath.distance(last, point) < spacing {
            return false
        }
        points.append(point)
        if points.count > limit {
            let last = points[points.count - 1]
            var halved = stride(from: 0, to: points.count - 1, by: 2).map { points[$0] }
            halved.append(last)
            points = halved
            spacing *= 2
        }
        return true
    }

    public mutating func clear() {
        points.removeAll()
        distance = 0
        spacing = firstSpacing
        counted = nil
    }
}

public enum TrackLogFormat {

    /// What each file holds; its suffix goes between the recording's name and ".csv".
    public enum Kind: String, Sendable {
        case gps
        case motion

        public var header: String {
            switch self {
            case .gps:
                return "time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m\n"
            case .motion:
                return "time,elapsed_s,g_long,g_lat,pitch_deg,roll_deg\n"
            }
        }
    }

    /// The file of this kind beside a recording's CSV: "drive.csv" gives "drive.gps.csv".
    public static func url(beside csv: URL, kind: Kind) -> URL {
        let name = csv.deletingPathExtension().lastPathComponent
        return csv.deletingLastPathComponent().appendingPathComponent("\(name).\(kind.rawValue).csv")
    }

    /// One row of the GPS file.
    public static func line(_ fix: GPSFix, elapsed: TimeInterval, timeZone: TimeZone) -> String {
        let cells = [
            CaptureFormat.timestamp(fix.time, timeZone: timeZone),
            String(format: "%.3f", max(elapsed, 0)),
            String(format: "%.6f", fix.point.latitude),
            String(format: "%.6f", fix.point.longitude),
            cell(fix.speed, "%.2f"),
            cell(fix.course, "%.1f"),
            cell(fix.altitude, "%.1f"),
            cell(fix.accuracy, "%.1f"),
        ]
        return cells.joined(separator: ",") + "\n"
    }

    /// One row of the motion file.
    public static func line(_ sample: MotionSample, elapsed: TimeInterval, timeZone: TimeZone) -> String {
        let reading = sample.reading
        let cells = [
            CaptureFormat.timestamp(sample.time, timeZone: timeZone),
            String(format: "%.3f", max(elapsed, 0)),
            String(format: "%.3f", reading.gLong),
            String(format: "%.3f", reading.gLat),
            String(format: "%.1f", reading.pitch),
            String(format: "%.1f", reading.roll),
        ]
        return cells.joined(separator: ",") + "\n"
    }

    /// A number in the given format, or an empty cell for nil or a value that is not finite.
    private static func cell(_ value: Double?, _ format: String) -> String {
        guard let value = value, value.isFinite else { return "" }
        return String(format: format, value)
    }
}

/// Writes one of the files beside a recording, a row at a time.
///
/// Elapsed time is counted from the recording's start and never goes backwards, even if
/// a fix arrives stamped a little earlier than the row before it.
public final class TrackLogWriter {

    public let url: URL
    public let kind: TrackLogFormat.Kind
    public let started: Date
    public private(set) var rows = 0

    private let handle: FileHandle
    private let timeZone: TimeZone
    private var lastElapsed: TimeInterval = 0
    private var isClosed = false

    /// Creates the file of `kind` beside the recording's CSV and writes its header.
    public init(beside csv: URL, kind: TrackLogFormat.Kind, started: Date, timeZone: TimeZone = .current) throws {
        let url = TrackLogFormat.url(beside: csv, kind: kind)
        self.url = url
        self.kind = kind
        self.started = started
        self.timeZone = timeZone
        try Data(kind.header.utf8).write(to: url)
        self.handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    /// Adds a fix. Only for a GPS file.
    public func write(_ fix: GPSFix) throws {
        guard kind == .gps else {
            throw OBDError.malformed("a fix goes in a GPS file")
        }
        try append(TrackLogFormat.line(fix, elapsed: elapsed(at: fix.time), timeZone: timeZone))
    }

    /// Adds a motion sample. Only for a motion file.
    public func write(_ sample: MotionSample) throws {
        guard kind == .motion else {
            throw OBDError.malformed("a motion sample goes in a motion file")
        }
        try append(TrackLogFormat.line(sample, elapsed: elapsed(at: sample.time), timeZone: timeZone))
    }

    /// Closes the file. A second call does nothing.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        try? handle.close()
    }

    private func elapsed(at time: Date) -> TimeInterval {
        // Rounded as written, so the next row compares against what the file says.
        let seconds = (time.timeIntervalSince(started) * 1000).rounded() / 1000
        lastElapsed = max(lastElapsed, seconds)
        return lastElapsed
    }

    private func append(_ line: String) throws {
        guard !isClosed else {
            throw OBDError.malformed("the file has already been closed")
        }
        try handle.write(contentsOf: Data(line.utf8))
        rows += 1
    }
}
