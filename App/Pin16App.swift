import SwiftUI

@main
struct Pin16App: App {
    @StateObject private var model = AppModel()
    @StateObject private var pages = PageStore(sample: LaunchOptions().samplePages)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(pages)
        }
    }
}
