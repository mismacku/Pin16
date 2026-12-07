import SwiftUI

/// The Recording page of Settings: what is saved beside each recording, and how often
/// the blocks are read for it.
struct SettingsRecordingPage: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Save the GPS track", isOn: $settings.recordGPS)
                    .frame(minHeight: 44)
                Toggle("Save motion", isOn: $settings.recordMotion)
                    .frame(minHeight: 44)
                Toggle("Read every block equally", isOn: $settings.recordEvenly)
                    .frame(minHeight: 44)
            } footer: {
                Text("Saved beside each recording: where the truck went, and how it moved. A recording saves the engine's values about seven times a second, fuel trims and timing two or three times, and the rest every couple of seconds. Reading every block equally saves them all about once a second instead.")
            }
        }
        .navigationTitle("Recording")
    }
}

/// The Copies page of Settings: the folder finished recordings are copied to.
struct SettingsCopiesPage: View {
    var body: some View {
        Form {
            ExportFolderSection()
        }
        .navigationTitle("Copies")
    }
}

/// The About page of Settings: which version of the app this is, and what it is for.
struct SettingsAboutPage: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: SettingsAppVersion.version)
                    .frame(minHeight: 44)
                LabeledContent("Build", value: SettingsAppVersion.build)
                    .frame(minHeight: 44)
                LabeledContent("Made for", value: "2012 Toyota Tacoma V6")
                    .frame(minHeight: 44)
            } footer: {
                Text("Pin16 is named for the 16-pin port the adapter plugs into. It reads live data, fault codes and identification from the truck, and changes one thing only: it clears the fault codes when you ask on the Codes tab and confirm.")
            }
        }
        .navigationTitle("About")
    }
}

/// The app's version and build, as `AppModel` writes them into a recording's details.
enum SettingsAppVersion {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    /// "0.2.0 (12)".
    static var both: String {
        "\(version) (\(build))"
    }
}
