import Foundation

/// What the launch arguments ask for. They exist so the app can be put on a given screen
/// without a tap, for screenshots in the Simulator (see `ci/screenshots.sh`):
///
///     -demo          connect to the built-in demo adapter at launch
///     -tab codes     open on a tab: live, codes or log
///
/// Neither changes what the app can send. The demo adapter has no radio behind it, and a
/// real link still goes through `ELM327Session` and `ReadOnlyPolicy`.
struct LaunchOptions {

    enum Tab: String {
        case live
        case codes
        case log
    }

    let demo: Bool
    let tab: Tab

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = arguments.contains("-demo")

        var chosen = Tab.live
        if let flag = arguments.firstIndex(of: "-tab") {
            let next = arguments.index(after: flag)
            if next < arguments.endIndex, let named = Tab(rawValue: arguments[next].lowercased()) {
                chosen = named
            }
        }
        tab = chosen
    }
}
