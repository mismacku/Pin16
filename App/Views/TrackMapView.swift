import CoreLocation
import MapKit
import OBDCore
import SwiftUI
import UIKit

/// This drive's track on a map as a page of the Dash, with the distance so far and the
/// GPS speed. The track starts again with each recording, or from the page's ··· menu.
///
/// On the Dash the map takes no touches: it follows the phone, and a swipe across it
/// still moves to the next page. GPS runs only while the page is in front (or while a
/// recording keeps its GPS track).
struct TrackMapView: View {
    @EnvironmentObject private var sensors: SensorHub

    private let isFront: Bool

    init(isFront: Bool = true) {
        self.isFront = isFront
    }

    private var needed: Set<SensorHub.Sensor> {
        isFront ? [.location] : []
    }

    private static let metresPerMile = 1609.344

    var body: some View {
        DashPageFrame {
            Button {
                sensors.clearTrack()
            } label: {
                Label("Clear track", systemImage: "trash")
            }
        } upright: {
            VStack(alignment: .leading, spacing: 12) {
                DashPageTitle(title: "Map")
                mapArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 10) {
                    distanceCell(figure: 30)
                    speedCell(figure: 30)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        } sideways: {
            HStack(alignment: .top, spacing: 12) {
                mapArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 10) {
                    distanceCell(figure: 30)
                    speedCell(figure: 30)
                    Spacer(minLength: 0)
                }
                .frame(width: 210)
            }
        }
        .usesPhoneSensors(needed)
    }

    @ViewBuilder
    private var mapArea: some View {
        if sensors.locationAccess == .denied {
            LocationDeniedNotice()
                .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            TrackMap(track: sensors.track)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func distanceCell(figure: CGFloat) -> some View {
        DashCell(title: "Distance", height: DashCellMetrics.height(figure: figure)) {
            CellFigure(
                text: DashFigure.number(sensors.distance / Self.metresPerMile, decimals: 1),
                unit: "mi",
                size: figure,
                weight: .bold
            )
        }
    }

    private func speedCell(figure: CGFloat) -> some View {
        let speed = sensors.gpsSpeed
        return DashCell(title: "GPS speed", height: DashCellMetrics.height(figure: figure)) {
            CellFigure(
                text: DashFigure.number(speed, decimals: 0),
                unit: DashFigure.unit("mph", for: speed),
                size: figure,
                weight: .bold
            )
        }
    }
}

/// The map itself, following the phone. It takes no touches, so it cannot be moved off
/// the truck, and a swipe over it is the Dash's.
private struct TrackMap: View {
    let track: [TrackPoint]

    @State private var position: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)

    private var coordinates: [CLLocationCoordinate2D] {
        track.map { (point: TrackPoint) -> CLLocationCoordinate2D in
            CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        }
    }

    var body: some View {
        Map(position: $position) {
            MapPolyline(coordinates: coordinates)
                .stroke(Color.blue, lineWidth: 4)
            UserAnnotation()
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Map of this drive")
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
                .accessibilityHidden(true)
            Text("Location is not allowed")
                .font(.headline)
            Text("The map, the GPS speed and the GPS file beside a recording need it. Allow Pin16 to use your location While Using the App in iOS Settings.")
                .font(.callout)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Button("Open iOS Settings") {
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
