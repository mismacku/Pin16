import Foundation

/// What the launch arguments ask for. They exist so the app can be put on a given screen
/// without a tap, for screenshots in the Simulator (see `ci/screenshots.sh`):
///
///     -demo          connect to the built-in demo adapter at launch
///     -tab codes     open on a tab: dash, data, recordings, codes or settings (any other
///                    name stops the app, so a screenshot cannot quietly show the wrong tab)
///     -landscape     turn the interface sideways, as on a dash mount
///     -samplepages   show a filled-in set of the Dash's pages (two of gauges, then every
///                    instrument) instead of the saved ones
///     -page 1        open the Dash tab on a page: 0 is the built-in Dash, 1 the first of
///                    the owner's pages, and one past the last the card for adding one
///     -edit          open that page of gauges ready for editing
///     -pages         open the Dash's Edit pages sheet
///     -record        with -demo: start a recording once connected
///     -recordsheet   open the Recordings tab's New recording sheet
///     -sampledrive   with -demo: show a hard pull (high revs, boost, hot fluids), so the
///                    Dash's caution and danger colours can be seen
///     -demodrive     with -demo: the demo adapter plays a drive that moves (a cruise, a
///                    full-throttle pull, a coast), round and round, in place of its
///                    one captured pass
///     -chart rpm     with -tab data: open that value's graph
///     -screen pulls  open one of the tab's screens: with -tab recordings pulls, trims or
///                    fillups; with -tab settings adapter, traffic, truck, limits,
///                    recording, copies or about
///     -samplepulls   show pulls made from the demo's drive instead of the recordings'
///     -pull report   with -screen pulls: open the first pull's report, or with
///                    "compare" the first two pulls side by side
///     -sampletrims   show a fuel trim map made from the demo's drive
///     -samplefillups show a few made-up fill-ups instead of the saved ones
///     -sampleexport  show Settings as it is once a folder has been chosen for copies
///                    of the recordings, without choosing one
///     -samplesummary show a made-up summary on a recording's page instead of its own
///     -beacon        write an empty file in the app's temporary folder once the screen
///                    has something to show, so the script can stop waiting (see
///                    `LaunchBeacon`)
///     -fillup        with -tab recordings: open the sheet for a new fill-up
///     -details       with -playback: open the recording's Charts and details
///     -diagnostics monitors   with -tab codes: open readiness, freezeframe or monitors
///     -clearsheet    with -tab codes: show the question Clear codes asks
///     -playback      with -demo: record the demo for a few seconds, then play that
///                    recording back and open it on the Recordings tab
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
        case recordings
        case codes
        case settings
    }

    let demo: Bool
    let landscape: Bool
    let samplePages: Bool
    let edit: Bool
    let editPages: Bool
    let details: Bool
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
    let pull: String?
    let tab: Tab
    let page: Int
    let chart: String?
    /// The screen `-screen` names, for the tab in front to open; each tab reads it as
    /// its own (`RecordingsScreen`, `SettingsScreen`).
    let screen: String?
    let diagnostics: DiagnosticsScreen?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = arguments.contains("-demo")
        landscape = arguments.contains("-landscape")
        samplePages = arguments.contains("-samplepages")
        edit = arguments.contains("-edit")
        editPages = arguments.contains("-pages")
        details = arguments.contains("-details")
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
        pull = Self.value(after: "-pull", in: arguments)?.lowercased()
        chart = Self.value(after: "-chart", in: arguments)
        screen = Self.value(after: "-screen", in: arguments)?.lowercased()
        diagnostics = Self.value(after: "-diagnostics", in: arguments)
            .flatMap { DiagnosticsScreen(rawValue: $0.lowercased()) }
        if let name = Self.value(after: "-tab", in: arguments) {
            // A tab that does not exist is a mistake in a screenshot script: stop, rather
            // than show the Dash under the wrong name.
            guard let named = Tab(rawValue: name.lowercased()) else {
                preconditionFailure("-tab \(name): there is no such tab")
            }
            tab = named
        } else {
            tab = .dash
        }
        page = max(Self.value(after: "-page", in: arguments).flatMap { Int($0) } ?? 0, 0)
    }

    /// The argument that follows a flag, if there is one.
    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        let next = arguments.index(after: index)
        return next < arguments.endIndex ? arguments[next] : nil
    }
}
