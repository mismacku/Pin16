import Foundation
import OBDCore

/// `page`: writes a recording's report page and prints the path it wrote.
enum PageCommand {

    static func run(_ arguments: [String]) throws {
        let options = try Arguments(arguments, single: ["--notes", "--out"], multiple: ["--earlier"])
        let csv = try ToolFiles.recording(try options.single("recording"))

        // The summary made on the phone is the one the owner has already seen, so it is
        // used as it is when it is current.
        let summary = try SummaryFiles.current(beside: csv)
            ?? SummaryFiles.make(csv: csv, pedal: nil, fuelCorrection: nil)

        var notes: String?
        if let path = options.value("--notes") {
            let url = try ToolFiles.existingFile(path, what: "notes file")
            guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
                throw ToolError(description: "notes file \(path) is not UTF-8 text")
            }
            notes = text
        }

        var earlier: [DriveSummary] = []
        for path in options.all("--earlier") {
            let url = try ToolFiles.existingFile(path, what: "earlier summary")
            do {
                earlier.append(try DriveSummary(data: try Data(contentsOf: url)))
            } catch {
                throw ToolError(description: "earlier summary \(path) is not a drive summary: \(error)")
            }
        }

        let out: URL
        if let path = options.value("--out") {
            out = URL(fileURLWithPath: path).standardizedFileURL
        } else {
            out = csv.deletingLastPathComponent()
                .appendingPathComponent(ReportPage.fileName(for: csv.deletingPathExtension().lastPathComponent))
        }

        let html = ReportPage.html(summary: summary, notes: notes, earlier: oldestFirst(earlier))
        try ToolFiles.write(Data(html.utf8), to: out)
        emit(out.path)
    }

    /// Oldest first by when each drive started. A summary without a start time goes
    /// first, and two that started together keep the order they were given in.
    static func oldestFirst(_ summaries: [DriveSummary]) -> [DriveSummary] {
        let keyed = summaries.enumerated().map { (offset: Int, summary: DriveSummary) -> (Date?, Int, DriveSummary) in
            (summary.started.flatMap(startDate), offset, summary)
        }
        return keyed.sorted { first, second in
            switch (first.0, second.0) {
            case let (a?, b?) where a != b: return a < b
            case (nil, _?): return true
            case (_?, nil): return false
            default: return first.1 < second.1
            }
        }.map { $0.2 }
    }

    /// Reads a sidecar's start time, "2026-12-05T13:40:02.512000-07:00", as a moment, so
    /// drives recorded under different UTC offsets still sort in the order they happened.
    static func startDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        // Six fraction digits are more than some parsers take: cut them to three.
        if let dot = text.firstIndex(of: "."), let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let digits = text[text.index(after: dot)..<zone]
            let shorter = text[..<dot] + "." + digits.prefix(3) + text[zone...]
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: String(shorter))
        }
        return nil
    }
}
