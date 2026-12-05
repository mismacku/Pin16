import SwiftUI

@main
struct Pin16App: App {
    @StateObject private var model = AppModel(sampleDrive: LaunchOptions().sampleDrive)
    @StateObject private var pages = PageStore(sample: LaunchOptions().samplePages)
    @StateObject private var recordings = RecordingStore()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(pages)
                .environmentObject(recordings)
                .environmentObject(settings)
        }
    }
}
