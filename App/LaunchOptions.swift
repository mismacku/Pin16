import Foundation

/// What the launch arguments ask for. They exist so the app can be put on a given screen
/// without a tap, for screenshots in the Simulator (see `ci/screenshots.sh`):
///
///     -demo          connect to the built-in demo adapter at launch
///     -tab codes     open on a tab: dash, data, drive, codes or log
///     -landscape     turn the interface sideways, as on a dash mount
///     -samplepages   show two filled-in custom pages instead of the saved ones
///     -page 1        open the Dash tab on a page: 0 is the Dash, 1 the first custom page
///     -edit          open that page ready for editing
///     -record        with -demo: start a recording once connected
///     -recordsheet   open the Log tab's New recording sheet
///     -sampledrive   with -demo: show a hard pull (high revs, boost, hot fluids), so the
///                    Dash's caution and danger colours can be seen
///     -demodrive     with -demo: the demo adapter plays a drive that moves (a cruise, a
///                    full-throttle pull, a coast), round and round, in place of its
///                    one captured pass
///     -chart rpm     with -tab data: open that value's graph
///     -screen trip   with -tab drive: open one of its screens: trip, timers, power,
///                    pulls, trims, fillups, gforce, inclinometer, map or settings
///     -samplepulls   show pulls made from the demo's drive instead of the recordings'
///     -pull report   with -screen pulls: open the first pull's report, or with
///                    "compare" the first two pulls side by side
///     -sampletrims   show a fuel trim map made from the demo's drive
///     -samplefillups show a few made-up fill-ups instead of the saved ones
///     -settings export   with -screen settings: scroll to a section: pedal or export
///     -sampleexport  show Settings as it is once a folder has been chosen for copies
///                    of the recordings, without choosing one
///     -samplesummary show a made-up summary on a recording's page instead of its own
///     -beacon        write an empty file in the app's temporary folder once the screen
///                    has something to show, so the script can stop waiting (see
///                    `LaunchBeacon`)
///     -fillup        with -screen fillups: open the sheet for a new fill-up
///     -diagnostics monitors   with -tab codes: open readiness, freezeframe or monitors
///     -clearsheet    with -tab codes: show the question Clear codes asks
///     -playback      with -demo: record the demo for a few seconds, then play that
///                    recording back and open it on the Log tab
///     -mark          with -record or -playback: mark two moments in the recording, one
///                    as from the phone and one as from the watch
///
/// None of them changes what the app can send, and none clears codes: `-clearsheet` only
/// shows the question. The demo adapter has no radio behind it, and a real link still
/// goes through `ELM327Session` and `ReadOnlyPolicy`.
struct LaunchOptions {

    enum Tab: String {
        case dash
        case data
        case drive
        case codes
        case log
    }

    let demo: Bool
    let landscape: Bool
    let samplePages: Bool
    let edit: Bool
    let sampleDrive: Bool
    let demoDrive: Bool
    let record: Bool
    let recordSheet: Bool
    let clearSheet: Bool
    let playback: Bool
    let mark: Bool
    let samplePulls: Bool
    let sampleTrims: Bool
    let sampleFillUps: Bool
    let newFillUp: Bool
    let sampleExport: Bool
    let sampleSummary: Bool
    let beacon: Bool
    let settingsSection: String?
    let pull: String?
    let tab: Tab
    let page: Int
    let chart: String?
    let screen: DriveScreen?
    let diagnostics: DiagnosticsScreen?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = arguments.contains("-demo")
        landscape = arguments.contains("-landscape")
        samplePages = arguments.contains("-samplepages")
        edit = arguments.contains("-edit")
        sampleDrive = arguments.contains("-sampledrive")
        demoDrive = arguments.contains("-demodrive")
        record = arguments.contains("-record")
        recordSheet = arguments.contains("-recordsheet")
        clearSheet = arguments.contains("-clearsheet")
        playback = arguments.contains("-playback")
        mark = arguments.contains("-mark")
        samplePulls = arguments.contains("-samplepulls")
        sampleTrims = arguments.contains("-sampletrims")
        sampleFillUps = arguments.contains("-samplefillups")
        newFillUp = arguments.contains("-fillup")
        sampleExport = arguments.contains("-sampleexport")
        sampleSummary = arguments.contains("-samplesummary")
        beacon = arguments.contains("-beacon")
        settingsSection = Self.value(after: "-settings", in: arguments)?.lowercased()
        pull = Self.value(after: "-pull", in: arguments)?.lowercased()
        chart = Self.value(after: "-chart", in: arguments)
        screen = Self.value(after: "-screen", in: arguments).flatMap { DriveScreen(rawValue: $0.lowercased()) }
        diagnostics = Self.value(after: "-diagnostics", in: arguments)
            .flatMap { DiagnosticsScreen(rawValue: $0.lowercased()) }
        tab = Self.value(after: "-tab", in: arguments).flatMap { Tab(rawValue: $0.lowercased()) } ?? .dash
        page = max(Self.value(after: "-page", in: arguments).flatMap { Int($0) } ?? 0, 0)
    }

    /// The argument that follows a flag, if there is one.
    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        let next = arguments.index(after: index)
        return next < arguments.endIndex ? arguments[next] : nil
    }
}
