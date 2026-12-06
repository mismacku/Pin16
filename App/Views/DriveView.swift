import SwiftUI

/// The screens the Drive tab leads to.
enum DriveScreen: String, Hashable {
    case trip
    case timers
    case power
    case pulls
    case trims
    case fillups
    case gforce
    case inclinometer
    case map
    case settings
}

/// The Drive tab: what the app works out about the drive (fuel, power, times), what the
/// phone itself can tell (G-force, tilt, where the truck went), and the settings.
struct DriveView: View {
    @State private var path: [DriveScreen]

    /// `open` pushes one screen at launch, for screenshots.
    /// Passed on to the screen opened at launch. Only launch arguments set them.
    private let pullLaunch: String?
    private let opensNewFillUp: Bool

    init(open: DriveScreen? = nil, pullLaunch: String? = nil, opensNewFillUp: Bool = false) {
        _path = State(initialValue: open.map { [$0] } ?? [])
        self.pullLaunch = pullLaunch
        self.opensNewFillUp = opensNewFillUp
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    link(.trip, "Trip computer", "fuelpump")
                    link(.timers, "Acceleration timers", "stopwatch")
                    link(.power, "Power", "bolt")
                } header: {
                    Text("Worked out from the engine")
                } footer: {
                    Text("Estimates from airflow, the air-fuel sensors and speed. They are also on the Data tab and can go on your own pages.")
                }

                Section {
                    link(.pulls, "Pulls", "flag.checkered")
                    link(.trims, "Fuel trims", "square.grid.3x3")
                    link(.fillups, "Fill-ups", "drop")
                } header: {
                    Text("Over time")
                } footer: {
                    Text("Full-throttle pulls found in your recordings, where the fuel trims sit across engine speed and load, and what the pump says against what the app worked out.")
                }

                Section {
                    link(.gforce, "G-force", "circle.dotted")
                    link(.inclinometer, "Inclinometer", "angle")
                    link(.map, "Map", "map")
                } header: {
                    Text("From the phone")
                }

                Section {
                    link(.settings, "Settings", "gearshape")
                }
            }
            .navigationTitle("Drive")
            .navigationDestination(for: DriveScreen.self) { screen in
                destination(screen)
            }
        }
    }

    private func link(_ screen: DriveScreen, _ title: String, _ symbol: String) -> some View {
        NavigationLink(value: screen) {
            Label(title, systemImage: symbol)
        }
    }

    @ViewBuilder
    private func destination(_ screen: DriveScreen) -> some View {
        switch screen {
        case .trip:
            TripView()
        case .timers:
            TimersView()
        case .power:
            PowerView()
        case .pulls:
            PullsView(launch: pullLaunch)
        case .trims:
            TrimMapView()
        case .fillups:
            FillUpsView(openNew: opensNewFillUp)
        case .gforce:
            GForceView()
        case .inclinometer:
            InclinometerView()
        case .map:
            TrackMapView()
        case .settings:
            SettingsView()
        }
    }
}
