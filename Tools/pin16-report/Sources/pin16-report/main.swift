import Foundation
import OBDCore

// The report tool's entry point. Each subcommand is a type of its own; this file only
// picks one, and turns what goes wrong into a message on stderr and an exit code, so a
// script that runs the tool can tell success from failure without reading its output.

/// The tool's own version. The package built by CI also carries a `VERSION` file with the
/// commit it was built from, which `--version` prints when it is there.
let toolVersion = "1.0"

let usage = """
    pin16-report: reads Pin16's recordings with the same code the app uses.

    Usage:
      pin16-report summary <recording.csv> [--save] [--pedal-released X --pedal-floored Y]
                           [--fuel-correction Z]
      pin16-report page <recording.csv> [--notes <file>] [--earlier <summary.json> ...]
                        [--out <file>]
      pin16-report scan <folder> [--json] [--needs-report]
      pin16-report changes <recording.csv> [--block 2125] [--max-per-byte N] [--json]
      pin16-report demo <folder>
      pin16-report --version
      pin16-report --help

    summary   Prints the recording's drive summary as JSON. --save also writes
              <name>.summary.json beside it.
    page      Writes the recording's report page, <name>.report.html beside it unless
              --out says otherwise, and prints the path written.
    scan      Lists every recording under the folder and what it has beside it.
    changes   Lists each moment a block's reply changed, byte by byte.
    demo      Writes a made-up recording into <folder>/<day>/ and prints its path.

    Exit codes: 0 done, 1 failed, 2 the command line was wrong. Messages go to stderr.
    """

/// A failure worth a plain message. `isUsage` marks a mistake on the command line.
struct ToolError: Error, CustomStringConvertible {
    let description: String
    var isUsage = false

    static func usage(_ text: String) -> ToolError {
        ToolError(description: text, isUsage: true)
    }
}

/// Writes a line to stderr.
func warn(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

/// Writes data to stdout as it is.
func emit(_ data: Data) {
    FileHandle.standardOutput.write(data)
}

/// Writes a line to stdout.
func emit(_ text: String) {
    emit(Data((text + "\n").utf8))
}

func run(_ arguments: [String]) throws {
    guard let command = arguments.first else {
        throw ToolError.usage("no command given")
    }
    let rest = Array(arguments.dropFirst())
    switch command {
    case "--help", "-h", "help":
        emit(usage)
    case "--version", "-V", "version":
        emit(versionText())
    case "summary":
        try SummaryCommand.run(rest)
    case "page":
        try PageCommand.run(rest)
    case "scan":
        try ScanCommand.run(rest)
    case "changes":
        try ChangesCommand.run(rest)
    case "demo":
        try DemoCommand.run(rest)
    default:
        throw ToolError.usage("unknown command: \(command)")
    }
}

/// "pin16-report 1.0", and the packaged build's `VERSION` file below it when present.
func versionText() -> String {
    var text = "pin16-report \(toolVersion)"
    if let directory = ToolFiles.executableDirectory,
       let data = try? Data(contentsOf: directory.appendingPathComponent("VERSION")),
       let stamp = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !stamp.isEmpty {
        text += "\n" + stamp
    }
    return text
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
    exit(0)
} catch let error as ToolError {
    warn("pin16-report: \(error.description)")
    if error.isUsage {
        warn("Run 'pin16-report --help' for the commands.")
        exit(2)
    }
    exit(1)
} catch let error as LocalizedError where error.errorDescription != nil {
    warn("pin16-report: \(error.errorDescription ?? "")")
    exit(1)
} catch let error as CocoaError {
    // A file that could not be read: say which, in words, not as an error dump.
    let path = error.userInfo[NSFilePathErrorKey] as? String ?? error.errorUserInfo[NSFilePathErrorKey] as? String
    warn("pin16-report: \(error.localizedDescription)" + (path.map { " (\($0))" } ?? ""))
    exit(1)
} catch {
    warn("pin16-report: \(error)")
    exit(1)
}
