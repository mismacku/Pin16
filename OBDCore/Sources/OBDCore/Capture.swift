import Foundation

// A recording, in the capture format of the owner's own analysis tools:
//
//     time,elapsed_s,2101,2125,0133
//     2026-12-05T13:40:02.512000-07:00,0.000,01ba002f…,2500000018000000,3351
//     2026-12-05T13:40:03.230000-07:00,0.718,01bb0030…,ERR,3351
//
// * `time`: the wall clock when the pass began, RFC 3339 with the UTC offset.
// * `elapsed_s`: seconds since the capture started, three decimals, never decreasing.
// * one column per block, headed by its key ("21AD"): the reply data in lower-case hex,
//   starting with the echoed block id, or `ERR` when the block did not answer.
//
// Each row is one whole pass: every block read once, in column order. Beside the CSV
// sits `<name>.csv.meta.json`, which says how the capture was made and how it ended.
// It is written before the first row, so a capture that dies still explains itself.
//
// Recording only writes down replies to requests the read-only policy already allows.

/// One pass over a capture's blocks.
public struct CaptureRow: Equatable, Sendable {
    /// When the pass began.
    public var time: Date
    /// Seconds since the capture started.
    public var elapsed: TimeInterval
    /// Reply data by block key, each starting with the echoed block id. A block that did
    /// not answer has no entry.
    public var replies: [String: [UInt8]]

    public init(time: Date, elapsed: TimeInterval, replies: [String: [UInt8]]) {
        self.time = time
        self.elapsed = elapsed
        self.replies = replies
    }
}

public enum CaptureFormat {

    /// The CSV's first line.
    public static func header(polls: [Poll]) -> String {
        (["time", "elapsed_s"] + polls.map(\.key)).joined(separator: ",") + "\n"
    }

    /// One row of the CSV.
    public static func line(_ row: CaptureRow, polls: [Poll], timeZone: TimeZone) -> String {
        var cells = [timestamp(row.time, timeZone: timeZone), String(format: "%.3f", max(row.elapsed, 0))]
        for poll in polls {
            if let reply = row.replies[poll.key] {
                cells.append(reply.map { String(format: "%02x", $0) }.joined())
            } else {
                cells.append("ERR")
            }
        }
        return cells.joined(separator: ",") + "\n"
    }

    /// "2026-12-05T13:40:02.512000-07:00": RFC 3339 to the microsecond, in the given
    /// zone, with the offset written out. Go's and Python's parsers both read it.
    public static func timestamp(_ date: Date, timeZone: TimeZone) -> String {
        // Round to the microsecond first, so the digits never spill over into a second
        // the calendar fields do not show.
        let micros = (date.timeIntervalSince1970 * 1_000_000).rounded()
        let seconds = (micros / 1_000_000).rounded(.down)
        let fraction = Int(micros - seconds * 1_000_000)
        let whole = Date(timeIntervalSince1970: seconds)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: whole)

        let offset = timeZone.secondsFromGMT(for: whole)
        let sign = offset < 0 ? "-" : "+"
        let minutes = abs(offset) / 60
        let clock = String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d.%06d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0,
            fraction
        )
        return clock + sign + String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "2026-12-05": the folder a capture made on that day goes in.
    public static func day(_ date: Date, timeZone: TimeZone) -> String {
        String(timestamp(date, timeZone: timeZone).prefix(10))
    }

    /// The blocks as the sidecar lists them: "21:01,21:25,01:33".
    public static func ids(_ polls: [Poll]) -> String {
        polls.map { String(format: "%02X:%02X", $0.service, $0.id) }.joined(separator: ",")
    }

    /// A file name made from what the owner typed: lower case, with anything but
    /// letters, digits, `-` and `_` turned into `-`. No spaces, no extension.
    public static func fileName(_ typed: String, fallback: String) -> String {
        var out = ""
        for scalar in typed.lowercased().unicodeScalars {
            let isPlain = (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9")
                || scalar == "-" || scalar == "_"
            if isPlain {
                out.unicodeScalars.append(scalar)
            } else if !out.hasSuffix("-") {
                out.append("-")
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? fallback : String(trimmed.prefix(60))
    }
}

/// The settings of one capture, as the sidecar's `run` and the analysis tools read them.
public struct CaptureRun: Codable, Equatable, Sendable {
    /// Always "run".
    public var meta: String
    /// Where the block list came from.
    public var config: String?
    /// The CAN ids requests go to and replies come from.
    public var tx: UInt32
    public var rx: UInt32
    public var baud: Int
    public var timeout: String
    /// Rows a second. Zero until the capture ends, then what it averaged.
    public var rate: Double
    /// The blocks, as "21:01,21:25".
    public var ids: String
    /// The CSV's file name.
    public var out: String?
    /// What made the capture.
    public var go: String?

    public init(polls: [Poll], listName: String, tx: UInt32, rx: UInt32, out: String, madeBy: String) {
        self.meta = "run"
        self.config = listName.isEmpty ? nil : "Pin16 list: " + listName
        self.tx = tx
        self.rx = rx
        self.baud = 500_000
        self.timeout = ""
        self.rate = 0
        self.ids = CaptureFormat.ids(polls)
        self.out = out
        self.go = madeBy
    }
}

/// The sidecar beside a capture's CSV.
public struct CaptureMeta: Codable, Equatable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var run: CaptureRun
    /// The CSV's data columns, in order.
    public var polls: [String]
    public var started: String
    /// Absent while the capture runs, and for good if it never ended cleanly.
    public var finished: String?
    /// The CSV's data rows. Zero until it is finished.
    public var samples: Int
    /// What stopped it, if not the owner.
    public var error: String?

    public init(run: CaptureRun, polls: [Poll], started: String) {
        self.format = Self.currentFormat
        self.run = run
        self.polls = polls.map(\.key)
        self.started = started
        self.finished = nil
        self.samples = 0
        self.error = nil
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(CaptureMeta.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }
}

/// Writes one capture: the CSV a row at a time, and the sidecar at the start and the end.
///
/// Every row is on disk as soon as it is written, so a capture cut short by a dead
/// battery or a closed app keeps all of them; only its sidecar is left without an end.
public final class CaptureWriter {

    public let csvURL: URL
    public let sidecarURL: URL
    public let polls: [Poll]
    public let started: Date
    public private(set) var samples = 0
    public private(set) var isFinished = false

    private var meta: CaptureMeta
    private let handle: FileHandle
    private let timeZone: TimeZone

    /// The sidecar of a capture's CSV.
    public static func sidecar(of csv: URL) -> URL {
        csv.deletingLastPathComponent().appendingPathComponent(csv.lastPathComponent + ".meta.json")
    }

    /// Creates `<directory>/<name>.csv` and its sidecar. If the name is taken, `-2`, `-3`
    /// and so on is added: a capture is never written over.
    public init(
        directory: URL,
        name: String,
        polls: [Poll],
        listName: String,
        tx: UInt32,
        rx: UInt32,
        madeBy: String,
        started: Date = Date(),
        timeZone: TimeZone = .current
    ) throws {
        guard !polls.isEmpty else {
            throw OBDError.malformed("a capture needs at least one block")
        }
        for poll in polls {
            try ReadOnlyPolicy.check(request: poll.request)
        }

        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory.appendingPathComponent(name + ".csv")
        var copy = 2
        while files.fileExists(atPath: url.path) || files.fileExists(atPath: Self.sidecar(of: url).path) {
            url = directory.appendingPathComponent("\(name)-\(copy).csv")
            copy += 1
        }

        self.csvURL = url
        self.sidecarURL = Self.sidecar(of: url)
        self.polls = polls
        self.started = started
        self.timeZone = timeZone
        let run = CaptureRun(polls: polls, listName: listName, tx: tx, rx: rx, out: url.lastPathComponent, madeBy: madeBy)
        self.meta = CaptureMeta(run: run, polls: polls, started: CaptureFormat.timestamp(started, timeZone: timeZone))

        // The sidecar first: if this place cannot be written, find out before the drive.
        try meta.encoded().write(to: sidecarURL, options: .atomic)
        try Data(CaptureFormat.header(polls: polls).utf8).write(to: url)
        self.handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    /// The capture's name: its CSV's file name without the extension.
    public var name: String {
        csvURL.deletingPathExtension().lastPathComponent
    }

    /// Adds one pass as a row.
    public func write(_ row: CaptureRow) throws {
        guard !isFinished else {
            throw OBDError.malformed("the capture has already finished")
        }
        try handle.write(contentsOf: Data(CaptureFormat.line(row, polls: polls, timeZone: timeZone).utf8))
        samples += 1
    }

    /// Completes the sidecar with the end time, the row count, the rate it averaged and,
    /// if something other than the owner stopped it, what. A second call does nothing.
    public func finish(error: String? = nil, at finished: Date = Date()) throws {
        guard !isFinished else { return }
        isFinished = true
        try? handle.close()

        meta.finished = CaptureFormat.timestamp(finished, timeZone: timeZone)
        meta.samples = samples
        meta.error = error
        let seconds = finished.timeIntervalSince(started)
        meta.run.rate = seconds > 0 ? (Double(samples) / seconds * 100).rounded() / 100 : 0
        try meta.encoded().write(to: sidecarURL, options: .atomic)
    }
}

/// A named list of blocks to record, like the owner's logger configs.
public struct CaptureList: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Block keys in recording order ("2101").
    public var keys: [String]

    public init(id: UUID = UUID(), name: String, polls: [Poll]) {
        self.id = id
        self.name = name
        self.keys = polls.map(\.key)
    }

    public var polls: [Poll] {
        keys.compactMap { Poll(key: $0) }
    }

    /// The ids as text the owner can edit: "21:01, 21:25".
    public var text: String {
        polls.map { String(format: "%02X:%02X", $0.service, $0.id) }.joined(separator: ", ")
    }
}

public enum CaptureIDs {

    /// The services a recording may read: the live-data ones, as the owner's logger has
    /// it. Each is on the read-only list with a two-byte request.
    public static let services: Set<UInt8> = [0x01, 0x06, 0x21]

    /// Reads block ids typed or pasted in any of the forms the owner's tools use:
    /// "21:01,21:37", "2101 2137", or one to a line. Returns the blocks in order, each
    /// once, and the pieces that cannot be recorded.
    public static func parse(_ text: String) -> (polls: [Poll], rejected: [String]) {
        let separators = CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)
        var polls: [Poll] = []
        var rejected: [String] = []
        for piece in text.components(separatedBy: separators) where !piece.isEmpty {
            guard let poll = Poll(key: piece),
                  services.contains(poll.service),
                  (try? ReadOnlyPolicy.check(request: poll.request)) != nil else {
                rejected.append(piece)
                continue
            }
            if !polls.contains(poll) {
                polls.append(poll)
            }
        }
        return (polls, rejected)
    }
}
