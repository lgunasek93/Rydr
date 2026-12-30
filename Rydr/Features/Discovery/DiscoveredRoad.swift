import Foundation
import CoreLocation

/// A scored candidate road produced by discovery. A value type (not the SwiftData
/// `ScenicRoute`) — discovery results are transient until the user saves one (Milestone 5),
/// at which point it's mapped to a persisted `ScenicRoute(source: .algorithmic)`.
struct DiscoveredRoad: Identifiable, Hashable {
    let id: String            // OSM way id (stringified)
    var name: String?
    var coordinates: [Coordinate]
    var curvatureScore: Double
    var lengthKm: Double
    var highway: String
    var speedLimitMph: Int = 35
    var isSpeedEstimated: Bool = false

    var speedBadgeText: String {
        isSpeedEstimated ? "~\(speedLimitMph) mph" : "\(speedLimitMph) mph"
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return "Unnamed \(highway.capitalized) road"
    }

    var clCoordinates: [CLLocationCoordinate2D] {
        coordinates.map(\.clLocationCoordinate)
    }
}
