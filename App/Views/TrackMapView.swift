import CoreLocation
import MapKit
import OBDCore
import SwiftUI
import UIKit

/// This drive's track on a map, with the distance so far and the GPS speed. The track
/// starts again with each recording.
struct TrackMapView: View {
    @EnvironmentObject private var sensors: SensorHub

    var body: some View {
        Group {
            if sensors.locationAccess == .denied {
                LocationDeniedNotice()
            } else {
                TrackMap(track: sensors.track)
                    .safeAreaInset(edge: .bottom) {
                        TrackPanel()
                    }
            }
        }
        .navigationTitle("Map")
        .onAppear { sensors.begin(.location) }
        .onDisappear { sensors.end(.location) }
    }
}

/// The map itself, following the phone until the owner moves it.
private struct TrackMap: View {
    let track: [TrackPoint]

    @State private var position: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)

    private var coordinates: [CLLocationCoordinate2D] {
        track.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    var body: some View {
        Map(position: $position) {
            MapPolyline(coordinates: coordinates)
                .stroke(Color.blue, lineWidth: 4)
            UserAnnotation()
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
    }
}

/// Distance and speed under the map.
private struct TrackPanel: View {
    @EnvironmentObject private var sensors: SensorHub

    private static let metresPerMile = 1609.344

    var body: some View {
        HStack(spacing: 16) {
            Reading(title: "Distance", value: String(format: "%.1f", sensors.distance / Self.metresPerMile), unit: "mi")
            Reading(title: "GPS speed", value: sensors.gpsSpeed.map { String(format: "%.0f", $0) } ?? "--", unit: "mph")
            Spacer()
            Button("Clear") {
                sensors.clearTrack()
            }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }
}

private struct Reading: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.title2.monospacedDigit().weight(.semibold))
                Text(unit)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

/// What the map shows when location is not allowed, with the way to allow it.
private struct LocationDeniedNotice: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "location.slash")
                .font(.largeTitle)
                .foregroundStyle(Color.secondary)
            Text("Location is not allowed")
                .font(.headline)
            Text("The map, the GPS speed and the GPS file beside a recording need it. Allow Pin16 to use your location While Using the App in Settings.")
                .font(.callout)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
