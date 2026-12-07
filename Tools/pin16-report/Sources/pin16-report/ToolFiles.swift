import Foundation
import OBDCore

/// Where the tool finds its own files, and the small file questions every command asks.
enum ToolFiles {

    /// The directory the running executable is in, links followed, so a link to the
    /// tool on the PATH still finds the files unpacked beside the real one.
    static var executableDirectory: URL? {
        #if os(Linux)
        let executable = URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath()
        #else
        guard let found = Bundle.main.executableURL else { return nil }
        let executable = found.resolvingSymlinksInPath()
        #endif
        return executable.deletingLastPathComponent()
    }

    /// The rules file, with the standard fields added, as the app uses it.
    ///
    /// `rules.json` sits in SwiftPM's resources directory beside the executable, both in
    /// the build folder and in the unpacked package, and is read from there directly.
    /// SwiftPM's own lookup (`Bundle.module`, behind `Rules.bundled()`) is not used: it
    /// also tries the absolute path the tool was built at, and when neither is there it
    /// stops the program with a crash instead of an error a script can read.
    static func rules() throws -> Rules {
        guard let directory = executableDirectory else {
            throw ToolError(description: "could not tell where the tool is, to find rules.json beside it")
        }
        let candidates = [
            "OBDCore_OBDCore.resources/rules.json",
            "OBDCore_OBDCore.bundle/Contents/Resources/rules.json",
            "OBDCore_OBDCore.bundle/rules.json",
        ]
        for candidate in candidates {
            let url = directory.appendingPathComponent(candidate)
            if let data = try? Data(contentsOf: url) {
                do {
                    return try Rules(data: data).addingStandardFields()
                } catch {
                    throw ToolError(description: "\(url.path) is not a rules file: \(error)")
                }
            }
        }
        throw ToolError(description: "rules.json is missing: the OBDCore_OBDCore.resources folder must sit beside the tool in \(directory.path)")
    }

    /// A file named on the command line, which must exist and be a file.
    static func existingFile(_ path: String, what: String) throws -> URL {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            if FileManager.default.fileExists(atPath: placeholder(for: url).path) {
                throw ToolError(description: "\(what) \(path) is in iCloud and not downloaded to this computer yet")
            }
            throw ToolError(description: "\(what) \(path) does not exist")
        }
        guard !isDirectory.boolValue else {
            throw ToolError(description: "\(what) \(path) is a folder, not a file")
        }
        return url
    }

    /// A recording's CSV named on the command line.
    static func recording(_ path: String) throws -> URL {
        let url = try existingFile(path, what: "recording")
        guard url.pathExtension.lowercased() == "csv" else {
            throw ToolError(description: "\(path) is not a recording: it does not end in .csv")
        }
        return url
    }

    /// The hidden file iCloud Drive leaves in place of one not yet downloaded:
    /// `.<name>.icloud` beside where the file would be.
    static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
    }

    /// When the file was last changed, nil if it is not there.
    static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The file's size in bytes, nil if it is not there.
    static func size(_ url: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue
    }

    /// Writes data to a file, replacing it whole, so a reader never sees half of it.
    static func write(_ data: Data, to url: URL) throws {
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ToolError(description: "could not write \(url.path): \(error.localizedDescription)")
        }
    }

    /// JSON as the tool prints it: indented, keys sorted, ending with a newline.
    static func json<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }
}

/// The summary saved beside a recording, and how a new one is made.
enum SummaryFiles {

    /// The settings a summary was made with.
    struct Settings {
        var pedal: PedalRange
        var fuelCorrection: Double
    }

    /// The saved summary if it is current: readable, made by this version of the
    /// arithmetic, and of this recording.
    static func current(beside csv: URL) -> DriveSummary? {
        guard let summary = DriveSummary.saved(beside: csv),
              summary.name == csv.deletingPathExtension().lastPathComponent else { return nil }
        return summary
    }

    /// A saved summary with the misfires its recording holds filled in, when it was saved
    /// before misfires were kept (see `DriveSummary.lacksMisfires`); the rest is as saved,
    /// made with the owner's own settings. Nothing is written: the saved file is the
    /// app's, which fills its own in and saves it the next time it opens the recording.
    static func withMisfires(_ summary: DriveSummary, csv: URL) throws -> DriveSummary {
        guard summary.lacksMisfires else { return summary }
        return try summary.fillingInMisfires(csv: csv, rules: try ToolFiles.rules())
    }

    /// The recording a summary file was saved beside, if it is there: `<name>.csv` for
    /// `<name>.summary.json`.
    static func recording(besideSummary url: URL, name: String) -> URL? {
        let csv = url.deletingLastPathComponent().appendingPathComponent(name + ".csv")
        guard DriveSummary.url(beside: csv).standardizedFileURL == url.standardizedFileURL,
              FileManager.default.fileExists(atPath: csv.path) else { return nil }
        return csv
    }

    /// The pedal readings and fuel correction of the summary saved beside the recording,
    /// even one made by an older version: those are the owner's settings from the phone,
    /// and a summary made again here should keep them. Nil when there is none to read.
    static func savedSettings(beside csv: URL) -> Settings? {
        guard let data = try? Data(contentsOf: DriveSummary.url(beside: csv)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let released = (object["pedalReleased"] as? NSNumber)?.doubleValue,
              let floored = (object["pedalFloored"] as? NSNumber)?.doubleValue,
              let correction = (object["fuelCorrection"] as? NSNumber)?.doubleValue,
              released.isFinite, floored.isFinite, correction.isFinite, correction > 0 else { return nil }
        return Settings(pedal: PedalRange(released: released, floored: floored), fuelCorrection: correction)
    }

    /// Makes the recording's summary now, with the given settings where there are any,
    /// then the saved summary's, then the standard ones.
    static func make(csv: URL, pedal: PedalRange?, fuelCorrection: Double?) throws -> DriveSummary {
        let saved = savedSettings(beside: csv)
        let rules = try ToolFiles.rules()
        return try DriveSummary.make(
            csv: csv,
            rules: rules,
            pedal: pedal ?? saved?.pedal ?? .standard,
            fuelCorrection: fuelCorrection ?? saved?.fuelCorrection ?? 1
        )
    }
}
