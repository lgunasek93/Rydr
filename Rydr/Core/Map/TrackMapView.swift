import SwiftUI
import MapKit
import CoreLocation

/// Reusable MapKit view that draws a recorded track as a polyline with start/end markers,
/// framing the camera to fit the whole route. Used by the Library drive detail (Milestone 2)
/// and reused for route previews later.
struct TrackMapView: View {
    let coordinates: [CLLocationCoordinate2D]
    var strokeColor: Color = Theme.accent

    var body: some View {
        Map(initialPosition: .region(TrackGeometry.regionFitting(coordinates))) {
            if coordinates.count >= 2 {
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        strokeColor,
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    )
            }
            if let start = coordinates.first {
                Annotation("Start", coordinate: start) { endpointDot(.green) }
                    .annotationTitles(.hidden)
            }
            if coordinates.count >= 2, let end = coordinates.last {
                Annotation("End", coordinate: end) { endpointDot(.red) }
                    .annotationTitles(.hidden)
            }
        }
    }

    private func endpointDot(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 14, height: 14)
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .shadow(radius: 1)
    }
}

/// Geometry helpers for framing a track on a map.
enum TrackGeometry {
    /// A region that contains all `coordinates`, padded so the route isn't flush to the edges.
    /// Falls back to a wide default when there's nothing to show.
    static func regionFitting(_ coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 33.45, longitude: -112.07), // Phoenix
                span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
            )
        }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coordinates {
            minLat = min(minLat, c.latitude);  maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.4, 0.004),
            longitudeDelta: max((maxLon - minLon) * 1.4, 0.004)
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}
