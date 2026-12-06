import SwiftUI

/// Pin16 on the wrist: a remote control for the phone's recording. It starts one, stops
/// it and marks moments in it, and talks only to the phone app, never to the truck.
///
/// `-state idle|recording|unreachable|notconnected` on the command line shows a fixed,
/// made-up state and sends nothing, for screenshots in the Simulator.
@main
@MainActor
struct Pin16WatchApp: App {
    @StateObject private var link = PhoneLink(arguments: ProcessInfo.processInfo.arguments)

    var body: some Scene {
        WindowGroup {
            RemoteView()
                .environmentObject(link)
        }
    }
}
