import OBDCore
import SwiftUI

/// The pages of the Settings tab, each opened from a row on its first screen. A launch
/// argument can open one (`-tab settings -screen truck`). Adapter traffic is a page of
/// Adapter, so `traffic` opens Adapter and the traffic on top of it.
enum SettingsScreen: String {
    case adapter
    case traffic
    case truck
    case limits
    case recording
    case copies
    case about
}

/// The Settings tab: the adapter and the link, the truck, the limits and alarms, what a
/// recording saves, where copies go, and which version this is, each a page of its own
/// opened from a row here. Every change is kept at once; there is nothing to save.
struct SettingsView: View {
    @State private var path: [SettingsScreen]

    /// `open` is a page to show at launch, for screenshots; nil shows the list.
    init(open: SettingsScreen? = nil) {
        _path = State(initialValue: Self.pages(opening: open))
    }

    var body: some View {
        NavigationStack(path: $path) {
            SettingsList()
                .navigationTitle("Settings")
                .navigationDestination(for: SettingsScreen.self) { (screen: SettingsScreen) in
                    SettingsPage(screen: screen)
                }
        }
    }

    /// The pages pushed to show `screen`.
    private static func pages(opening screen: SettingsScreen?) -> [SettingsScreen] {
        guard let screen = screen else { return [] }
        if screen == .traffic {
            return [.adapter, .traffic]
        }
        return [screen]
    }
}

/// The tab's first screen: a row for each page, saying in a line what is on it.
private struct SettingsList: View {
    var body: some View {
        List {
            Section {
                SettingsAdapterRow()
            }
            Section {
                SettingsRow(
                    screen: .truck,
                    title: "Truck",
                    detail: "Weight, fuel correction, pedal readings",
                    symbol: "car.side"
                )
                SettingsRow(
                    screen: .limits,
                    title: "Limits and alarms",
                    detail: "Caution and danger levels, sound, voice",
                    symbol: "bell"
                )
            }
            Section {
                SettingsRow(
                    screen: .recording,
                    title: "Recording",
                    detail: "GPS track, motion, how blocks are read",
                    symbol: "record.circle"
                )
                SettingsCopiesRow()
            }
            Section {
                SettingsAboutRow()
            }
        }
    }
}

/// The page a row of the list opens.
private struct SettingsPage: View {
    @EnvironmentObject private var model: AppModel

    let screen: SettingsScreen

    var body: some View {
        switch screen {
        case .adapter:
            SettingsAdapterPage()
        case .traffic:
            AdapterTrafficView(store: model.logStore)
        case .truck:
            SettingsTruckPage()
        case .limits:
            SettingsLimitsPage()
        case .recording:
            SettingsRecordingPage()
        case .copies:
            SettingsCopiesPage()
        case .about:
            SettingsAboutPage()
        }
    }
}

/// A row of the list: the page's symbol and name, and a line under the name.
private struct SettingsRow: View {
    let screen: SettingsScreen
    let title: String
    let detail: String
    let symbol: String
    var detailColor = Color.secondary
    var symbolColor = Look.accent

    var body: some View {
        NavigationLink(value: screen) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(detailColor)
                        .lineLimit(1)
                }
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(symbolColor)
            }
        }
        .frame(minHeight: 44)
    }
}

/// The Adapter row: how the link stands, in one line, and the symbol in its colour.
private struct SettingsAdapterRow: View {
    @EnvironmentObject private var model: AppModel

    private var words: SettingsLinkWords {
        SettingsLinkWords(model: model)
    }

    var body: some View {
        SettingsRow(
            screen: .adapter,
            title: "Adapter",
            detail: words.line,
            symbol: "cable.connector",
            symbolColor: words.color
        )
    }
}

/// The Copies row: the chosen folder, or what is wrong with copying to it.
private struct SettingsCopiesRow: View {
    @EnvironmentObject private var exportFolder: ExportFolderStore

    private var detail: String {
        if exportFolder.status.isProblem {
            return exportFolder.status.text
        }
        return exportFolder.folderName ?? "No folder chosen"
    }

    var body: some View {
        SettingsRow(
            screen: .copies,
            title: "Copies",
            detail: detail,
            symbol: "folder",
            detailColor: exportFolder.status.isProblem ? Color.red : Color.secondary
        )
    }
}

/// The About row, with the version and build beside it.
private struct SettingsAboutRow: View {
    var body: some View {
        NavigationLink(value: SettingsScreen.about) {
            LabeledContent {
                Text(SettingsAppVersion.both)
                    .monospacedDigit()
            } label: {
                Label {
                    Text("About")
                } icon: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Look.accent)
                }
            }
        }
        .frame(minHeight: 44)
    }
}
