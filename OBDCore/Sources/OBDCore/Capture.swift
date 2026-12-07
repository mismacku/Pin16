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
// A capture whose sidecar has `"pace": "2101"` was made at that block's pace instead: a
// row is written each time that block is read, several times a second, and every other
// column holds its block's latest reply, read in turn in between and carried until it is
// read again (see `CapturePace`). The rows are complete either way, and the file reads
// the same.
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
    /// The block whose every read wrote a row, when the capture was made at one block's
    /// pace (see `CapturePace`). Absent when each row is one whole pass.
    public var pace: String?
    /// Where the recording's time went, half a minute at a time (see `CaptureTiming`).
    /// Absent from captures made before this was kept.
    public var timing: [CaptureTiming]?

    public init(run: CaptureRun, polls: [Poll], started: String, pace: Poll? = nil) {
        self.format = Self.currentFormat
        self.run = run
        self.polls = polls.map(\.key)
        self.started = started
        self.finished = nil
        self.samples = 0
        self.error = nil
        self.pace = pace?.key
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
    /// The block whose pace the rows are written at, or nil for a whole pass to a row.
    public let lead: Poll?
    public let started: Date
    public private(set) var samples = 0
    public private(set) var isFinished = false
    /// Where the time has gone so far, to be written to the sidecar when it is finished.
    public var timing: [CaptureTiming] = []

    private var meta: CaptureMeta
    private let handle: FileHandle
    private let timeZone: TimeZone

    /// The sidecar of a capture's CSV.
    public static func sidecar(of csv: URL) -> URL {
        csv.deletingLastPathComponent().appendingPathComponent(csv.lastPathComponent + ".meta.json")
    }

    /// Creates `<directory>/<name>.csv` and its sidecar. If the name is taken, `-2`, `-3`
    /// and so on is added: a capture is never written over. `lead` is the block whose
    /// pace the rows will be written at (it must be one of `polls`), or nil for a whole
    /// pass to a row.
    public init(
        directory: URL,
        name: String,
        polls: [Poll],
        lead: Poll? = nil,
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
        self.lead = lead.flatMap { polls.contains($0) ? $0 : nil }
        self.started = started
        self.timeZone = timeZone
        let run = CaptureRun(polls: polls, listName: listName, tx: tx, rx: rx, out: url.lastPathComponent, madeBy: madeBy)
        self.meta = CaptureMeta(
            run: run, polls: polls, started: CaptureFormat.timestamp(started, timeZone: timeZone), pace: self.lead
        )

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

    /// Adds one row.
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
        meta.timing = timing.isEmpty ? nil : timing
        let seconds = finished.timeIntervalSince(started)
        meta.run.rate = seconds > 0 ? (Double(samples) / seconds * 100).rounded() / 100 : 0
        try meta.encoded().write(to: sidecarURL, options: .atomic)
    }
}

/// One row of a recording being gathered a block at a time.
///
/// A row is one whole pass: each of the capture's blocks read once, in column order.
/// The reads need not be back to back. While the app is on screen other reads are
/// slipped in between them to keep the gauges moving, and those are not recorded.
public struct CapturePass: Sendable {

    public let polls: [Poll]

    private var index = 0
    private var replies: [String: [UInt8]] = [:]
    private var began: Date?

    /// `polls` must not be empty; `CaptureWriter` never has an empty list.
    public init(polls: [Poll]) {
        self.polls = polls
    }

    /// The block the row needs next.
    public var wanted: Poll {
        polls[index]
    }

    /// Takes the reply to `wanted`, or nil if it did not answer. `asked` is when the
    /// request went out. When that was the row's last block, returns the row, timed
    /// from its first block.
    public mutating func take(_ reply: [UInt8]?, asked: Date, captureStarted: Date) -> CaptureRow? {
        if index == 0 {
            began = asked
            replies = [:]
        }
        if let reply = reply {
            replies[wanted.key] = reply
        }
        index += 1
        guard index >= polls.count else { return nil }
        index = 0
        let time = began ?? asked
        return CaptureRow(time: time, elapsed: time.timeIntervalSince(captureStarted), replies: replies)
    }
}

/// Something to record, named for what it shows and not for its block ids.
public struct CaptureGroup: Identifiable, Equatable, Sendable {
    /// A short stable name the app remembers a choice by.
    public let id: String
    public let title: String
    public let detail: String
    public let polls: [Poll]
    /// Ticked the first time: the groups the app's own screens are made from.
    public let isStandard: Bool
}

/// What a recording can be made of, on the 2012 Tacoma V6. Each group is one or more
/// read-only live-data blocks; a recording reads the ticked groups' blocks, in this
/// order, once per row.
public enum CaptureGroups {

    public static let all: [CaptureGroup] = [
        group("engine", "Engine basics",
              "RPM, load, throttle, pedal, airflow, speed, coolant, intake air, battery", "21:01", standard: true),
        group("trims", "Fuel trims and timing",
              "Fuel trim on both banks and ignition advance", "21:03", standard: true),
        group("airfuel", "Air-fuel sensors",
              "Both banks' sensor readings", "21:04", standard: true),
        group("catalyst", "Catalyst temperatures",
              "The ECU's own estimate for both catalysts", "21:05", standard: true),
        group("intake2", "Intake air, second reading",
              "Intake air temperature as a second block reports it", "21:51", standard: true),
        group("transmission", "Transmission",
              "Shift lever, commanded gear, lock-up, fluid temperature", "21:25,21:85,21:82", standard: true),
        group("cam", "Cam timing",
              "Target and actual cam advance, both banks", "21:AD", standard: true),
        group("barometer", "Barometric pressure",
              "What the boost estimate is measured against", "01:33", standard: true),
        group("knock", "Knock",
              "The ECU's knock feedback and learned value, and the decel fuel cut", "21:37"),
        group("misfire", "Misfire counts",
              "Misfires counted on each cylinder", "21:45"),
        group("misfire-monitor", "Misfire monitor",
              "The emissions monitor's misfire totals, overall and for each cylinder", "06:A1,06:A2,06:A3,06:A4,06:A5,06:A6,06:A7"),
        group("trims-standard", "Fuel trims, standard",
              "Short and long term on both banks, as a generic scan tool reads them", "01:06,01:07,01:08,01:09"),
        group("airfuel-standard", "Air-fuel sensors, standard",
              "Lambda and sensor current on both banks", "01:34,01:38"),
        group("evap", "EVAP purge",
              "Commanded purge and tank vapor pressure", "01:2E,01:53"),
        group("pedal-load", "Pedal and absolute load",
              "Pedal position and absolute load, as a generic scan tool reads them", "01:49,01:43"),
    ]

    /// The groups ticked until the owner chooses otherwise.
    public static var standard: Set<String> {
        Set(all.filter(\.isStandard).map(\.id))
    }

    /// The blocks of the chosen groups, in the catalogue's order, each once.
    public static func polls(for chosen: Set<String>) -> [Poll] {
        var out: [Poll] = []
        for group in all where chosen.contains(group.id) {
            for poll in group.polls where !out.contains(poll) {
                out.append(poll)
            }
        }
        return out
    }

    /// The chosen groups' titles, for the capture's sidecar: "Engine basics, Knock".
    public static func summary(of chosen: Set<String>) -> String {
        all.filter { chosen.contains($0.id) }.map(\.title).joined(separator: ", ")
    }

    private static func group(_ id: String, _ title: String, _ detail: String, _ ids: String, standard: Bool = false) -> CaptureGroup {
        CaptureGroup(id: id, title: title, detail: detail, polls: CaptureIDs.parse(ids).polls, isStandard: standard)
    }
}

public enum CaptureIDs {

    /// The services a recording may read: the live-data ones, as the owner's logger has
    /// it. Each is on the read-only list with a two-byte request.
    public static let services: Set<UInt8> = [0x01, 0x06, 0x21]

    /// Reads block ids written "21:01,21:37", "2101 2137" or one to a line. Returns the
    /// blocks in order, each once, and the pieces that cannot be recorded.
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
