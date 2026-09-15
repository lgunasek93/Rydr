import Foundation
import CoreLocation

/// A curated "Featured" road, decoded from the bundled `Featured.json` (plan §4, §8).
/// Read-only shipped data — not user data, not in the SwiftData store.
struct FeaturedRoute: Identifiable, Hashable {
    let id: String
    var name: String
    var region: String
    var blurb: String
    var coordinates: [Coordinate]
    var curvatureScore: Double
    var lengthKm: Double

    var clCoordinates: [CLLocationCoordinate2D] { coordinates.map(\.clLocationCoordinate) }
    var startCoordinate: CLLocationCoordinate2D? { coordinates.first?.clLocationCoordinate }
}

/// Loads and holds the curated Featured set once at launch.
struct FeaturedRoutesStore {
    static let shared = FeaturedRoutesStore()
    let routes: [FeaturedRoute]

    init() {
        guard let url = Bundle.main.url(forResource: "Featured", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            routes = []
            return
        }
        routes = (try? JSONDecoder().decode(FeaturedFile.self, from: data))?.routes
            .map(FeaturedRoute.init) ?? []
    }

    /// Featured routes whose start falls within a box — for merging into a discovery result
    /// set (plan §6 step 5).
    func routesStarting(in box: BoundingBox) -> [FeaturedRoute] {
        routes.filter { route in
            guard let start = route.coordinates.first else { return false }
            return start.latitude >= box.south && start.latitude <= box.north
                && start.longitude >= box.west && start.longitude <= box.east
        }
    }
}

// MARK: - Bundled file shape

private struct FeaturedFile: Decodable {
    let routes: [Curated]

    struct Curated: Decodable {
        let id: String
        let name: String
        let region: String
        let blurb: String
        let lengthKm: Double
        let curvatureScore: Double
        let polyline: [Coordinate]
    }
}

private extension FeaturedRoute {
    nonisolated init(_ c: FeaturedFile.Curated) {
        self.init(
            id: c.id, name: c.name, region: c.region, blurb: c.blurb,
            coordinates: c.polyline, curvatureScore: c.curvatureScore, lengthKm: c.lengthKm
        )
    }
}
