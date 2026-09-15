import Foundation
import CoreLocation
import Observation

/// Orchestrates algorithmic discovery: location → bounding box → cache-or-fetch → curvature
/// score → rank → top N (plan §6). Fails cleanly offline, falling back to any cached tile.
@Observable
final class RoadDiscoveryService {
    enum Status: Equatable {
        case idle
        case loading
        case loaded(count: Int, fromCache: Bool)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var roads: [DiscoveredRoad] = []

    @ObservationIgnored private let client = OverpassClient()
    @ObservationIgnored private let cache = TileCache()

    /// Score range across the current results, for color normalization.
    var scoreRange: ClosedRange<Double> {
        let scores = roads.map(\.curvatureScore)
        guard let lo = scores.min(), let hi = scores.max(), hi > lo else { return 0...1 }
        return lo...hi
    }

    /// Location access is off — surface a settings hint instead of searching.
    func setDenied() {
        status = .failed("Turn on location access in Settings to find roads near you.")
    }

    /// Couldn't obtain a location fix.
    func setLocationError() {
        status = .failed("Couldn't get your location. Make sure you have a GPS signal.")
    }

    func discover(around center: CLLocationCoordinate2D) async {
        status = .loading

        let box = BoundingBox
            .around(center, radiusMeters: DiscoveryTuning.searchRadiusMeters)
            .snappedToGrid(DiscoveryTuning.tileSizeDegrees)

        // Serve a fresh cached tile instantly.
        if let cached = cache.load(box: box) {
            roads = rank(cached)
            status = .loaded(count: roads.count, fromCache: true)
            return
        }

        do {
            let ways = try await client.fetchRoads(in: box)
            cache.save(box: box, ways: ways)
            roads = rank(ways)
            status = .loaded(count: roads.count, fromCache: false)
        } catch {
            // Offline / busy: fall back to a stale tile if we have one.
            if let stale = cache.loadIgnoringTTL(box: box) {
                roads = rank(stale)
                status = .loaded(count: roads.count, fromCache: true)
            } else {
                roads = []
                let message = (error as? OverpassError)?.errorDescription
                    ?? "Couldn't load roads. Try again."
                status = .failed(message)
            }
        }
    }

    /// Score every way, drop junk and too-straight roads, sort twistiest-first, keep top N.
    private func rank(_ ways: [OverpassWay]) -> [DiscoveredRoad] {
        var scored: [DiscoveredRoad] = []
        scored.reserveCapacity(ways.count)
        for way in ways {
            let result = Curvature.score(way.coordinates)
            guard result.isValid, result.score >= DiscoveryTuning.minCurvatureScore else { continue }
            scored.append(
                DiscoveredRoad(
                    id: String(way.id),
                    name: way.name,
                    coordinates: way.coordinates,
                    curvatureScore: result.score,
                    lengthKm: result.lengthKm,
                    highway: way.highway
                )
            )
        }
        scored.sort { $0.curvatureScore > $1.curvatureScore }
        return Array(scored.prefix(DiscoveryTuning.topResultCount))
    }
}
