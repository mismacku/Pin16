import Foundation

/// What the launch arguments ask for. They exist so the app can be put on a given screen
/// without a tap, for screenshots in the Simulator (see `ci/screenshots.sh`):
///
///     -demo          connect to the built-in demo adapter at launch
///     -tab codes     open on a tab: dash, data, codes or log
///     -landscape     turn the interface sideways, as on a dash mount
///     -samplepages   show two filled-in custom pages instead of the saved ones
///     -page 1        open the Dash tab on a page: 0 is the Dash, 1 the first custom page
///     -edit          open that page ready for editing
///     -record        with -demo: start a recording once connected
///     -recordsheet   open the Log tab's New recording sheet
///     -sampledrive   with -demo: show a hard pull (high revs, boost, hot fluids), so the
///                    Dash's caution and danger colours can be seen
///
/// None of them changes what the app can send. The demo adapter has no radio behind it,
/// and a real link still goes through `ELM327Session` and `ReadOnlyPolicy`.
struct LaunchOptions {

    enum Tab: String {
        case dash
        case data
        case codes
        case log
    }

    let demo: Bool
    let landscape: Bool
    let samplePages: Bool
    let edit: Bool
    let sampleDrive: Bool
    let record: Bool
    let recordSheet: Bool
    let tab: Tab
    let page: Int

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = arguments.contains("-demo")
        landscape = arguments.contains("-landscape")
        samplePages = arguments.contains("-samplepages")
        edit = arguments.contains("-edit")
        sampleDrive = arguments.contains("-sampledrive")
        record = arguments.contains("-record")
        recordSheet = arguments.contains("-recordsheet")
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
