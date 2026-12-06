import Foundation

// Marks: moments the driver points out during a recording, by tapping Mark on the phone
// or on the watch when something is felt or heard. They are kept beside the capture in
// `<name>.marks.csv`, so the capture itself stays exactly what the analysis tools read:
//
//     time,elapsed_s,source
//     2026-12-05T13:40:02.512000-07:00,12.512,watch
//
// `time` is written as the capture writes it, `elapsed_s` is seconds since the capture
// started (three decimals, never decreasing), and `source` says where the tap was made.
// Rows go to disk as they are written.

/// One marked moment of a recording.
public struct DriveMark: Equatable, Sendable {

    /// Where the tap was made.
    public enum Source: String, Sendable {
        case phone
        case watch
    }

    /// Seconds since the capture started.
    public var elapsed: TimeInterval
    public var source: Source

    public init(elapsed: TimeInterval, source: Source) {
        self.elapsed = elapsed
        self.source = source
    }
}

/// The layout of a marks file.
public enum MarkLogFormat {

    public static let header = "time,elapsed_s,source\n"

    /// The marks file beside a recording's CSV: "drive.csv" gives "drive.marks.csv".
    public static func url(beside csv: URL) -> URL {
        let name = csv.deletingPathExtension().lastPathComponent
        return csv.deletingLastPathComponent().appendingPathComponent("\(name).marks.csv")
    }

    /// One row of the file.
    public static func line(time: Date, elapsed: TimeInterval, source: DriveMark.Source, timeZone: TimeZone) -> String {
        let cells = [
            CaptureFormat.timestamp(time, timeZone: timeZone),
            String(format: "%.3f", max(elapsed, 0)),
            source.rawValue,
        ]
        return cells.joined(separator: ",") + "\n"
    }
}

/// Writes a recording's marks file a row at a time. The file is made by the first mark,
/// so a recording nobody marked has none.
public final class MarkWriter {

    public let url: URL
    /// When the capture started: marks are timed from here.
    public let started: Date
    public private(set) var marks: [DriveMark] = []

    private let timeZone: TimeZone
    private var handle: FileHandle?
    private var isClosed = false

    /// Nothing is written until the first mark.
    public init(beside csv: URL, started: Date, timeZone: TimeZone = .current) {
        self.url = MarkLogFormat.url(beside: csv)
        self.started = started
        self.timeZone = timeZone
    }

    /// Adds a mark at `time` and returns it. A time before the capture started, or
    /// before the mark written last, is moved up to it, so the file never runs backwards.
    @discardableResult
    public func write(at time: Date, source: DriveMark.Source) throws -> DriveMark {
        guard !isClosed else {
            throw OBDError.malformed("the marks file is closed")
        }
        if handle == nil {
            try Data(MarkLogFormat.header.utf8).write(to: url)
            let opened = try FileHandle(forWritingTo: url)
            try opened.seekToEnd()
            handle = opened
        }
        // Rounded as written, so what is returned is what the file says.
        let seconds = (time.timeIntervalSince(started) * 1000).rounded() / 1000
        let elapsed = max(seconds, marks.last?.elapsed ?? 0, 0)
        let line = MarkLogFormat.line(
            time: started.addingTimeInterval(elapsed), elapsed: elapsed, source: source, timeZone: timeZone
        )
        try handle?.write(contentsOf: Data(line.utf8))
        let mark = DriveMark(elapsed: elapsed, source: source)
        marks.append(mark)
        return mark
    }

    /// Closes the file. A second call does nothing.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        try? handle?.close()
        handle = nil
    }
}

/// Reads a marks file. Columns are found by name, so one added later does not break it;
/// a row that cannot be read is skipped, and an unknown source is taken for the phone.
public enum MarkReader {

    public static func read(_ text: String) throws -> [DriveMark] {
        let lines = CaptureReading.completeLines(of: text)
        guard let first = lines.first else { throw CaptureReadError.notACapture }
        let header = CaptureReading.cells(of: first.replacingOccurrences(of: "\u{FEFF}", with: ""))
        guard let elapsedColumn = header.firstIndex(of: "elapsed_s") else {
            throw CaptureReadError.notACapture
        }
        let sourceColumn = header.firstIndex(of: "source")

        var marks: [DriveMark] = []
        for line in lines.dropFirst() {
            let cells = CaptureReading.cells(of: line)
            guard cells.count > elapsedColumn, let elapsed = Double(cells[elapsedColumn]),
                  elapsed.isFinite, elapsed >= 0 else { continue }
            var source = DriveMark.Source.phone
            if let column = sourceColumn, column < cells.count,
               let named = DriveMark.Source(rawValue: cells[column]) {
                source = named
            }
            marks.append(DriveMark(elapsed: elapsed, source: source))
        }
        return marks.sorted { $0.elapsed < $1.elapsed }
    }

    public static func load(_ url: URL) throws -> [DriveMark] {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CaptureReadError.unreadable
        }
        return try read(text)
    }
}
