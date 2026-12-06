import Foundation
import OBDCore

/// `demo`: writes a made-up recording for smoke tests, through `CaptureWriter`, so it is
/// exactly what the app writes. Nothing in it was measured.
enum DemoCommand {

    /// Three of the demo's forty-second loops: three pulls.
    static let seconds = 3 * DemoDrive.loopSeconds
    /// About the pace the app reads the truck at.
    static let readsPerSecond = 14.0
    /// A fixed made-up start, so every run writes the same bytes: 2026-11-14 08:15:04.118
    /// at UTC-7. A fixed offset and not a named zone, so no time zone files are needed.
    static let started = Date(timeIntervalSince1970: 1_794_669_304.118)
    static let timeZone = TimeZone(secondsFromGMT: -7 * 3600) ?? TimeZone(secondsFromGMT: 0)!
    static let name = "demo-0815"
    /// Where a mark is made, seconds in: the middle of the second loop's pull.
    static let markAt = DemoDrive.loopSeconds + 12

    static func run(_ arguments: [String]) throws {
        let options = try Arguments(arguments)
        let folder = URL(fileURLWithPath: try options.single("folder")).standardizedFileURL
        let directory = folder.appendingPathComponent(CaptureFormat.day(started, timeZone: timeZone), isDirectory: true)

        // The writer would add "-2" to a taken name, which would make the output differ
        // from run to run; a second run into the same folder is refused instead.
        let csvURL = directory.appendingPathComponent(name + ".csv")
        if FileManager.default.fileExists(atPath: csvURL.path) {
            throw ToolError(description: "\(csvURL.path) already exists")
        }

        let rules = try ToolFiles.rules()
        let polls = CaptureGroups.polls(for: CaptureGroups.standard)
        let lead = CaptureGather.lead(for: polls, rules: rules)
        var gather = CaptureGather(polls: polls, lead: lead, rules: rules)
        let writer = try CaptureWriter(
            directory: directory, name: name, polls: polls, lead: lead,
            listName: "demo drive", tx: 0x7E0, rx: 0x7E8,
            madeBy: "pin16-report \(toolVersion) demo (made-up data)",
            started: started, timeZone: timeZone
        )
        let marks = MarkWriter(beside: writer.csvURL, started: started, timeZone: timeZone)

        // The same loop as `DemoDrive.reading`, a reply at a time, written as it goes.
        let reads = Int((seconds * readsPerSecond).rounded(.down))
        var marked = false
        for read in 0..<reads {
            let elapsed = Double(read) / readsPerSecond
            let poll = gather.wanted
            let reply = DemoDrive.blocks(at: elapsed, rules: rules)[poll.key]
                ?? (DemoAdapter.capturedBlocks[poll.key] ?? DemoAdapter.capturedPIDs[poll.key])
                    .flatMap { DemoAdapter.bytes(fromHex: $0) }
            let asked = started.addingTimeInterval(elapsed)
            if let row = gather.take(reply, asked: asked, captureStarted: started) {
                try writer.write(row)
            }
            if !marked, elapsed >= markAt {
                try marks.write(at: asked, source: .phone)
                marked = true
            }
        }
        marks.close()
        try writer.finish(at: started.addingTimeInterval(seconds))
        emit(writer.csvURL.path)
    }
}
