import Foundation
import CoreLocation
import Observation

/// Orchestrates algorithmic discovery: location → bounding box → cache-or-fetch → curvature
/// score → rank → top N (plan §6). Fails cleanly offline, falling back to any cached tile.
///
/// Concurrency: the project defaults to `@MainActor` isolation for unannotated declarations
/// (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`), so this class is explicitly `@MainActor` —
/// every mutation of `status`/`roads` happens there, matching UI reads and avoiding a data
/// race. The CPU-heavy part of discovery (decoding/scoring potentially hundreds of ways via
/// `rank`) is pulled out into a `nonisolated` function and run on a detached task
/// (`rankOffMain`), so it never blocks the main thread. `rank` and everything it calls
/// (`Curvature.score`, `SpeedLimitParser.parse`, `GeoMath`, the relevant `DiscoveryTuning`
/// accessors) are marked `nonisolated` so that loop runs start-to-finish off the main actor
/// with no per-way hops back.
@Observable
@MainActor
final class RoadDiscoveryService {
    enum Status: Equatable {
        case idle
        case loading
        case loaded(count: Int, fromCache: Bool)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var roads: [DiscoveredRoad] = []

    /// Score range across the current results, for color normalization. Recomputed once
    /// whenever `roads` is assigned (see `setRoads`), instead of being a computed property
    /// that re-scanned `roads` twice per access — that was O(n^2) when read once per row in
    /// MainDriveView's ForEach.
    private(set) var scoreRange: ClosedRange<Double> = 0...1

    @ObservationIgnored private let client = OverpassClient()
    @ObservationIgnored private let cache = TileCache()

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
            setRoads(await Self.rankOffMain(cached))
            status = .loaded(count: roads.count, fromCache: true)
            return
        }

        do {
            let ways = try await client.fetchRoads(in: box)
            cache.save(box: box, ways: ways)
            setRoads(await Self.rankOffMain(ways))
            status = .loaded(count: roads.count, fromCache: false)
        } catch {
            if Task.isCancelled { return }
            // Offline / busy: fall back to a stale tile if we have one.
            if let stale = cache.loadIgnoringTTL(box: box) {
                setRoads(await Self.rankOffMain(stale))
                status = .loaded(count: roads.count, fromCache: true)
            } else {
                setRoads([])
                let message = (error as? OverpassError)?.errorDescription
                    ?? "Couldn't load roads. Try again."
                status = .failed(message)
            }
        }
    }

    /// Assigns `roads` and recomputes `scoreRange` in the same place, on the main actor.
    /// (Not a `didSet` on `roads` — `@Observable`'s macro expansion doesn't reliably support
    /// property observers on tracked stored properties, so this explicit helper is used at
    /// every assignment site instead.)
    private func setRoads(_ newRoads: [DiscoveredRoad]) {
        roads = newRoads
        let scores = newRoads.map(\.curvatureScore)
        if let lo = scores.min(), let hi = scores.max(), hi > lo {
            scoreRange = lo...hi
        } else {
            scoreRange = 0...1
        }
    }

    /// Runs `rank` on a detached task so the decode-sized, CPU-heavy scoring loop never runs
    /// on the main actor. `rank` is `nonisolated`, so nothing inside it hops back to main.
    private static func rankOffMain(_ ways: [OverpassWay]) async -> [DiscoveredRoad] {
        await Task.detached(priority: .userInitiated) {
            rank(ways)
        }.value
    }

    /// Score every way, drop junk, slow, and too-straight roads, sort twistiest-first, keep top N.
    /// `nonisolated` so it can run off the main actor (see `rankOffMain`); it only touches its
    /// argument and thread-safe `DiscoveryTuning`/`UserDefaults` reads, never `self`'s state.
    nonisolated private static func rank(_ ways: [OverpassWay]) -> [DiscoveredRoad] {
        let minSpeed = DiscoveryTuning.minSpeedMph
        let excludeNeighborhood = DiscoveryTuning.excludeNeighborhoodRoads
        let distanceFilter = DiscoveryTuning.distanceFilter
        let customMiles = DiscoveryTuning.customDistanceMiles

        var scored: [DiscoveredRoad] = []
        scored.reserveCapacity(ways.count)
        for way in ways {
            // Filter neighborhood / minor unclassified roads if enabled
            if excludeNeighborhood && way.highway.lowercased() == "unclassified" {
                continue
            }

            // Resolve effective speed limit (explicit maxspeed tag or highway-class baseline)
            let speedEstimate = SpeedLimitParser.parse(maxspeed: way.maxspeed, highway: way.highway)
            if minSpeed > 0 && speedEstimate.mph < minSpeed {
                continue
            }

            let result = Curvature.score(way.coordinates)
            guard result.isValid, result.score >= DiscoveryTuning.minCurvatureScore else { continue }
            guard distanceFilter.matches(lengthKm: result.lengthKm, customTargetMiles: customMiles) else { continue }
            scored.append(
                DiscoveredRoad(
                    id: String(way.id),
                    name: way.name,
                    coordinates: way.coordinates,
                    curvatureScore: result.score,
                    lengthKm: result.lengthKm,
                    highway: way.highway,
                    speedLimitMph: speedEstimate.mph,
                    isSpeedEstimated: speedEstimate.isEstimated
                )
            )
        }
        scored.sort { $0.curvatureScore > $1.curvatureScore }
        return Array(scored.prefix(DiscoveryTuning.topResultCount))
    }
}
