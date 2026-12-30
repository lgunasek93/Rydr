import SwiftUI
import MapKit
import CoreLocation

/// Segment of a track colored according to speed or curvature metrics.
struct TrackMapSegment: Identifiable {
    var id: Int
    var coordinates: [CLLocationCoordinate2D]
    var color: Color
}

/// Reusable MapKit view that draws a recorded track as a polyline with start/end markers,
/// optional multi-colored heatmap segments, and an interactive animated vehicle cursor.
struct TrackMapView: View {
    let coordinates: [CLLocationCoordinate2D]
    var strokeColor: Color = Theme.accent
    var segments: [TrackMapSegment]? = nil
    var scrubbedCoordinate: CLLocationCoordinate2D? = nil
    var scrubbedHeading: Double? = nil
    var isInteractive: Bool = true

    var body: some View {
        Map(
            initialPosition: .region(TrackGeometry.regionFitting(coordinates)),
            interactionModes: isInteractive ? .all : []
        ) {
            // Render heatmap segments if present
            if let segments = segments, !segments.isEmpty {
                ForEach(segments) { seg in
                    MapPolyline(coordinates: seg.coordinates)
                        .stroke(
                            seg.color,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                        )
                }
            } else if coordinates.count >= 2 {
                // Solid default polyline
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        strokeColor,
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                    )
            }

            // Start marker
            if let start = coordinates.first {
                Annotation("Start", coordinate: start) { endpointDot(.green) }
                    .annotationTitles(.hidden)
            }

            // End marker
            if coordinates.count >= 2, let end = coordinates.last {
                Annotation("End", coordinate: end) { endpointDot(.red) }
                    .annotationTitles(.hidden)
            }

            // Interactive replay vehicle marker
            if let scrubbed = scrubbedCoordinate {
                Annotation("Car", coordinate: scrubbed) {
                    ZStack {
                        Circle()
                            .fill(Theme.featured.opacity(0.35))
                            .frame(width: 36, height: 36)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 22, height: 22)
                            .shadow(color: .black.opacity(0.3), radius: 3)

                        Image(systemName: "location.north.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.featured)
                            .rotationEffect(.degrees(scrubbedHeading ?? 0))
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .allowsHitTesting(isInteractive)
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
