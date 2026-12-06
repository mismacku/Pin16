import SwiftUI

@main
struct Pin16App: App {
    @StateObject private var model: AppModel
    @StateObject private var recordings: RecordingStore
    @StateObject private var watch: WatchBridge
    @StateObject private var pages = PageStore(sample: LaunchOptions().samplePages)
    @StateObject private var settings = AppSettings()
    @StateObject private var history = HistoryStore()
    @StateObject private var alarms = AlarmCenter()
    @StateObject private var drive = DriveComputer()
    @StateObject private var sensors = SensorHub()
    @StateObject private var playback = PlaybackController()
    @StateObject private var trims = TrimMapStore()
    @StateObject private var fillUps = FillUpStore()
    @StateObject private var lockScreen = LockScreenController()
    @StateObject private var summaries = SummaryStore()
    @StateObject private var exportFolder = ExportFolderStore()
    @StateObject private var beacon = LaunchBeacon()

    init() {
        // The watch link is opened here, not when a view appears: iOS may launch the app
        // out of sight just to hand it a message from the watch, and no view appears then.
        let model = AppModel(sampleDrive: LaunchOptions().sampleDrive, demoDrive: LaunchOptions().demoDrive)
        let recordings = RecordingStore()
        let watch = WatchBridge()
        watch.attach(to: model, recordings: recordings)
        _model = StateObject(wrappedValue: model)
        _recordings = StateObject(wrappedValue: recordings)
        _watch = StateObject(wrappedValue: watch)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(pages)
                .environmentObject(recordings)
                .environmentObject(settings)
                .environmentObject(history)
                .environmentObject(alarms)
                .environmentObject(drive)
                .environmentObject(sensors)
                .environmentObject(playback)
                .environmentObject(watch)
                .environmentObject(trims)
                .environmentObject(fillUps)
                .environmentObject(lockScreen)
                .environmentObject(summaries)
                .environmentObject(exportFolder)
                .onAppear {
                    // Each of these follows the model from here on. They are attached
                    // before anything connects, so none misses the start of a drive.
                    history.attach(to: model)
                    alarms.attach(to: model, settings: settings)
                    drive.attach(to: model, settings: settings)
                    sensors.attach(to: model, settings: settings)
                    playback.attach(to: model)
                    trims.attach(to: model)
                    fillUps.attach(to: drive, settings: settings, model: model)
                    lockScreen.attach(to: model, alarms: alarms)
                    // The summary is written first and the copy follows it: a summary
                    // saved beside a recording changes the list the copy watches.
                    summaries.attach(to: model, recordings: recordings, settings: settings)
                    exportFolder.attach(to: model, recordings: recordings, summaries: summaries)
                    beacon.attach(to: model)
                }
        }
    }
}
