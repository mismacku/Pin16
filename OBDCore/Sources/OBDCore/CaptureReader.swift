import Foundation

// Reads back what `CaptureWriter` wrote, for playing a drive again and drawing it.
//
// A capture on the phone may have been cut short (a dead battery, a closed app), copied
// through a computer that gave it Windows line endings, or left without its sidecar, so
// the reader takes what it can and skips what it cannot, rather than refusing the file.

/// Why a capture could not be read at all.
public enum CaptureReadError: Error, Equatable, LocalizedError {
    /// The first line is not a capture's header.
    case notACapture
    /// The file is not text.
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .notACapture:
            return "This file is not a recording: its first line does not start with time,elapsed_s."
        case .unreadable:
            return "This file could not be read as text."
        }
    }
}

/// One row of a capture as read back.
public struct CaptureReadRow: Equatable, Sendable {
    /// Seconds since the capture started.
    public let elapsed: TimeInterval
    /// The `time` cell as written: "2026-12-05T13:40:02.512000-07:00".
    public let time: String
    /// Reply data by block key ("2101"), starting with the echoed block id. A block whose
    /// cell was `ERR`, empty or not hex has no entry.
    public let replies: [String: [UInt8]]

    public init(elapsed: TimeInterval, time: String, replies: [String: [UInt8]]) {
        self.elapsed = elapsed
        self.time = time
        self.replies = replies
    }
}

/// One point of a value over a recording.
public struct SeriesPoint: Equatable, Sendable {
    public let elapsed: TimeInterval
    public let value: Double

    public init(elapsed: TimeInterval, value: Double) {
        self.elapsed = elapsed
        self.value = value
    }
}

/// One field's values across a recording, in the rules file's own (metric) units.
public struct FieldSeries: Equatable, Sendable, Identifiable {
    public let field: Field
    public let points: [SeriesPoint]

    public var id: String { field.name }

    public init(field: Field, points: [SeriesPoint]) {
        self.field = field
        self.points = points
    }

    /// At most about `limit` points, for drawing. The recording is cut into equal runs
    /// of points and each run keeps its lowest and highest, in time order, so a short
    /// spike still shows on a chart a few hundred points wide.
    public func thinned(to limit: Int) -> FieldSeries {
        guard limit >= 2, points.count > limit else { return self }
        let runs = limit / 2
        let size = Int((Double(points.count) / Double(runs)).rounded(.up))
        var kept: [SeriesPoint] = []
        var start = 0
        while start < points.count {
            let run = points[start..<min(start + size, points.count)]
            var low = run.startIndex
            var high = run.startIndex
            for index in run.indices {
                if run[index].value < run[low].value { low = index }
                if run[index].value > run[high].value { high = index }
            }
            kept.append(run[min(low, high)])
            if low != high {
                kept.append(run[max(low, high)])
            }
            start += size
        }
        return FieldSeries(field: field, points: kept)
    }
}

/// A capture read back: its rows, in time order, and its sidecar if there was one.
public struct CaptureReading: Equatable, Sendable {
    /// The block columns, in the CSV's order, as keys ("2101", "0133").
    public let blocks: [String]
    /// The rows that could be read, `elapsed` never decreasing.
    public let rows: [CaptureReadRow]
    /// Nil when the sidecar is missing or cannot be read.
    public let meta: CaptureMeta?

    /// Reads a capture's CSV text and, if there is one, its sidecar.
    ///
    /// Every row `CaptureWriter` writes ends with a newline, so a last line without one
    /// was cut short and is left out. A row whose elapsed time is not a number, or that
    /// has too few cells, is skipped; a row timed before the one above it is taken as
    /// being at the same moment.
    public init(csv text: String, sidecar: Data? = nil) throws {
        let lines = Self.completeLines(of: text)
        guard let first = lines.first else { throw CaptureReadError.notACapture }

        // A spreadsheet that saved the file may have put a byte-order mark in front.
        let header = Self.cells(of: first.replacingOccurrences(of: "\u{FEFF}", with: ""))
        guard header.count >= 2, header[0] == "time", header[1] == "elapsed_s" else {
            throw CaptureReadError.notACapture
        }
        let keys = header.dropFirst(2).map { cell in Poll(key: cell)?.key ?? cell.uppercased() }

        var rows: [CaptureReadRow] = []
        var latest: TimeInterval = 0
        for line in lines.dropFirst() {
            let cells = Self.cells(of: line)
            guard cells.count >= 2 + keys.count, let seconds = Double(cells[1]), seconds.isFinite else { continue }
            let elapsed = max(seconds, latest)
            latest = elapsed

            var replies: [String: [UInt8]] = [:]
            for (offset, key) in keys.enumerated() {
                let cell = cells[2 + offset]
                if cell.isEmpty || cell.uppercased() == "ERR" { continue }
                if let bytes = DemoAdapter.bytes(fromHex: cell) {
                    replies[key] = bytes
                }
            }
            rows.append(CaptureReadRow(elapsed: elapsed, time: cells[0], replies: replies))
        }

        self.blocks = keys
        self.rows = rows
        self.meta = sidecar.flatMap { try? CaptureMeta(data: $0) }
    }

    /// Reads a capture from its files. A missing or broken sidecar is not an error.
    public static func load(csv: URL, sidecar: URL? = nil) throws -> CaptureReading {
        let data = try Data(contentsOf: csv)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CaptureReadError.unreadable
        }
        let meta = try? Data(contentsOf: sidecar ?? CaptureWriter.sidecar(of: csv))
        return try CaptureReading(csv: text, sidecar: meta)
    }

    /// Seconds from the start to the last row.
    public var duration: TimeInterval {
        rows.last?.elapsed ?? 0
    }

    /// The row that was current at `position` seconds in: the last one that began at or
    /// before it, or the first if `position` is before them all. Nil with no rows.
    public func row(at position: TimeInterval) -> CaptureReadRow? {
        guard let first = rows.first else { return nil }
        guard first.elapsed <= position else { return first }
        // The last row with elapsed <= position.
        var low = 0
        var high = rows.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if rows[middle].elapsed <= position {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return rows[low]
    }

    /// Each field of `rules` that the recording has a block for and that decodes at
    /// least once, with its values over the whole recording, in the rules' order.
    public func series(rules: Rules) -> [FieldSeries] {
        let present = Set(blocks)
        var out: [FieldSeries] = []
        for field in rules.fields {
            guard let key = Poll(key: field.poll)?.key, present.contains(key) else { continue }
            var points: [SeriesPoint] = []
            for row in rows {
                if let reply = row.replies[key], let value = field.extract(reply) {
                    points.append(SeriesPoint(elapsed: row.elapsed, value: value))
                }
            }
            if !points.isEmpty {
                out.append(FieldSeries(field: field, points: points))
            }
        }
        return out
    }

    /// The lines that end with a newline, without it or the carriage return before it
    /// that a Windows line ending has. Split by scalar: as characters, "\r\n" is one.
    static func completeLines(of text: String) -> [String] {
        var lines = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
        // What follows the last newline is a line cut short, or nothing.
        lines.removeLast()
        return lines.map { line in
            var scalars = String.UnicodeScalarView(line)
            if scalars.last == "\r" {
                scalars.removeLast()
            }
            return String(scalars)
        }
    }

    /// The cells of one line.
    static func cells(of line: String) -> [String] {
        line.components(separatedBy: ",")
    }
}

/// One fix of a GPS track recorded beside a capture.
public struct RecordedFix: Equatable, Sendable {
    /// Seconds since the capture started.
    public let elapsed: TimeInterval
    public let latitude: Double
    public let longitude: Double
    /// Metres a second; nil when the phone did not know.
    public let speed: Double?

    public init(elapsed: TimeInterval, latitude: Double, longitude: Double, speed: Double?) {
        self.elapsed = elapsed
        self.latitude = latitude
        self.longitude = longitude
        self.speed = speed
    }
}

/// Reads `<name>.gps.csv`: `time,elapsed_s,lat,lon,speed_mps,course_deg,altitude_m,accuracy_m`,
/// an empty cell where a value was unknown. Columns are found by name, so one added
/// later does not break it.
public enum TrackReader {

    public static func read(_ text: String) throws -> [RecordedFix] {
        let lines = CaptureReading.completeLines(of: text)
        guard let first = lines.first else { throw CaptureReadError.notACapture }
        let header = CaptureReading.cells(of: first.replacingOccurrences(of: "\u{FEFF}", with: ""))
        guard let elapsedColumn = header.firstIndex(of: "elapsed_s"),
              let latColumn = header.firstIndex(of: "lat"),
              let lonColumn = header.firstIndex(of: "lon") else {
            throw CaptureReadError.notACapture
        }
        let speedColumn = header.firstIndex(of: "speed_mps")

        var points: [RecordedFix] = []
        for line in lines.dropFirst() {
            let cells = CaptureReading.cells(of: line)
            guard cells.count > max(elapsedColumn, latColumn, lonColumn),
                  let elapsed = Double(cells[elapsedColumn]),
                  let lat = Double(cells[latColumn]), let lon = Double(cells[lonColumn]),
                  (-90...90).contains(lat), (-180...180).contains(lon) else { continue }
            var speed: Double?
            if let column = speedColumn, column < cells.count {
                speed = Double(cells[column])
            }
            points.append(RecordedFix(elapsed: elapsed, latitude: lat, longitude: lon, speed: speed))
        }
        return points
    }

    public static func load(_ url: URL) throws -> [RecordedFix] {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CaptureReadError.unreadable
        }
        return try read(text)
    }
}
