import Foundation
import CoreLocation

/// A lat/lon bounding box. Used to build Overpass queries and key the tile cache (plan §6).
struct BoundingBox: Equatable {
    var south: Double
    var west: Double
    var north: Double
    var east: Double

    /// Overpass expects `south,west,north,east`.
    var queryString: String {
        "\(south),\(west),\(north),\(east)"
    }

    /// A box roughly `radiusMeters` around a center point.
    static func around(_ center: CLLocationCoordinate2D, radiusMeters: Double) -> BoundingBox {
        let latDelta = radiusMeters / 111_000.0
        let lonScale = max(cos(center.latitude * .pi / 180), 0.01)
        let lonDelta = radiusMeters / (111_000.0 * lonScale)
        return BoundingBox(
            south: center.latitude - latDelta,
            west: center.longitude - lonDelta,
            north: center.latitude + latDelta,
            east: center.longitude + lonDelta
        )
    }

    /// Snap outward to a degree grid so nearby searches share the same cache tile.
    func snappedToGrid(_ grid: Double) -> BoundingBox {
        BoundingBox(
            south: (south / grid).rounded(.down) * grid,
            west: (west / grid).rounded(.down) * grid,
            north: (north / grid).rounded(.up) * grid,
            east: (east / grid).rounded(.up) * grid
        )
    }
}
