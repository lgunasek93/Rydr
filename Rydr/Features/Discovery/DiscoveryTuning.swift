import Foundation

/// All discovery + curvature-scoring knobs in one place. Getting these right is an
/// iterative, empirical process (plan §7) — tune against roads you actually know.
enum DiscoveryTuning {
    // MARK: Search
    /// Radius around the query point to search (meters). ~20 km default.
    static let searchRadiusMeters: Double = 20_000
    /// OSM highway classes considered drivable "scenic" roads. Excludes residential,
    /// service, living_street, motorway, and trunk (plan §6 step 2).
    static let highwayWhitelist = ["secondary", "tertiary", "unclassified", "primary"]
    /// How many top roads to keep and render.
    static let topResultCount = 30

    // MARK: Curvature scoring (plan §7)
    /// Resample spacing in meters — all heading math runs on these points, not raw nodes.
    static let resampleStepMeters: Double = 20
    /// Reject roads shorter than this (km) — too short to be a real driving road.
    static let minRoadLengthKm: Double = 0.5
    /// Reject roads with fewer resampled points than this.
    static let minResampledPoints = 8
    /// Score floor (degrees of heading change per km) to count as "twisty enough" to show.
    /// A dead-straight road is ~0; a flowing back road ~40–120; a tight canyon ~150+.
    static let minCurvatureScore: Double = 40
    /// A near-closed short loop (start≈end) is a roundabout / parking loop, not a road.
    static let loopRejectDistanceMeters: Double = 40
    static let loopRejectMaxLengthKm: Double = 1.0

    // MARK: Tile cache (plan §6)
    /// Cache TTL — never re-query the same tile within this window.
    static let tileCacheTTL: TimeInterval = 7 * 24 * 3600
    /// Grid size (degrees) the search box is snapped to for cache keys (~11 km at 0.1°).
    static let tileSizeDegrees: Double = 0.1
}
