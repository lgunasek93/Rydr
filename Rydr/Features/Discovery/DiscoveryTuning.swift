import Foundation

/// All discovery + curvature-scoring knobs in one place. Getting these right is an
/// iterative, empirical process (plan §7) — tune against roads you actually know.
enum DiscoveryTuning {
    // MARK: Search defaults
    static let defaultSearchRadiusMeters: Double = 20_000
    nonisolated static let defaultMinCurvatureScore: Double = 40
    nonisolated static let defaultMinSpeedMph: Int = 40
    nonisolated static let defaultExcludeNeighborhoodRoads: Bool = true
    static let speedLimitOptions: [Int] = [0, 35, 45, 55]
    static let defaultDistanceFilterRaw: String = RoadDistanceFilter.any.rawValue
    nonisolated static let defaultCustomDistanceMiles: Double = 15.0

    /// Radius around the query point to search (meters). User-configurable, ~20 km default.
    static var searchRadiusMeters: Double {
        get {
            let val = UserDefaults.standard.double(forKey: "tuning_searchRadiusMeters")
            return val > 0 ? val : defaultSearchRadiusMeters
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "tuning_searchRadiusMeters")
        }
    }

    /// Score floor (degrees of heading change per km) to count as "twisty enough" to show.
    /// A dead-straight road is ~0; a flowing back road ~40–120; a tight canyon ~150+.
    /// `nonisolated`: read per-way inside `RoadDiscoveryService.rank`'s off-main-actor scoring
    /// task; without this, every way would hop back to the main actor to check the threshold.
    nonisolated static var minCurvatureScore: Double {
        get {
            let val = UserDefaults.standard.double(forKey: "tuning_minCurvatureScore")
            return val > 0 ? val : defaultMinCurvatureScore
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "tuning_minCurvatureScore")
        }
    }

    /// Minimum speed limit (mph) a road must have to be returned. 0 means "Any speed".
    /// `nonisolated`: read inside `RoadDiscoveryService.rank`'s off-main-actor scoring task.
    /// `UserDefaults` is thread-safe, so this is safe to read off the main actor.
    nonisolated static var minSpeedMph: Int {
        get {
            let key = "tuning_minSpeedMph"
            if UserDefaults.standard.object(forKey: key) != nil {
                return UserDefaults.standard.integer(forKey: key)
            }
            return defaultMinSpeedMph
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "tuning_minSpeedMph")
        }
    }

    /// Whether to exclude minor unclassified neighborhood roads from discovery.
    /// `nonisolated`: read inside `RoadDiscoveryService.rank`'s off-main-actor scoring task.
    nonisolated static var excludeNeighborhoodRoads: Bool {
        get {
            let key = "tuning_excludeNeighborhoodRoads"
            if UserDefaults.standard.object(forKey: key) != nil {
                return UserDefaults.standard.bool(forKey: key)
            }
            return defaultExcludeNeighborhoodRoads
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "tuning_excludeNeighborhoodRoads")
        }
    }

    /// Active total distance filter.
    /// `nonisolated`: read inside `RoadDiscoveryService.rank`'s off-main-actor scoring task.
    nonisolated static var distanceFilter: RoadDistanceFilter {
        get {
            let key = "tuning_distanceFilter"
            if let raw = UserDefaults.standard.string(forKey: key),
               let filter = RoadDistanceFilter(rawValue: raw) {
                return filter
            }
            return .any
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "tuning_distanceFilter")
        }
    }

    /// Target distance in miles when distanceFilter is .custom.
    /// `nonisolated`: read inside `RoadDiscoveryService.rank`'s off-main-actor scoring task.
    nonisolated static var customDistanceMiles: Double {
        get {
            let val = UserDefaults.standard.double(forKey: "tuning_customDistanceMiles")
            return val > 0 ? val : defaultCustomDistanceMiles
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "tuning_customDistanceMiles")
        }
    }

    /// Base OSM highway classes considered drivable "scenic" roads. Excludes residential,
    /// service, living_street, motorway, and trunk (plan §6 step 2).
    static let baseHighwayWhitelist = ["secondary", "tertiary", "unclassified", "primary"]

    /// Active highway classes. When neighborhood roads are excluded, we drop "unclassified"
    /// at query time to cut Overpass query size and server processing time by up to 75%.
    static var highwayWhitelist: [String] {
        if excludeNeighborhoodRoads {
            return ["secondary", "tertiary", "primary"]
        }
        return baseHighwayWhitelist
    }

    /// How many top roads to keep and render.
    /// `nonisolated`: `let` constants have no isolation of their own, but explicit here for
    /// clarity — read from `RoadDiscoveryService.rank`'s off-main-actor scoring task.
    nonisolated static let topResultCount = 30

    // MARK: Curvature scoring (plan §7)
    /// Resample spacing in meters — all heading math runs on these points, not raw nodes.
    /// `nonisolated`: read from `Curvature.score`'s off-main-actor scoring context.
    nonisolated static let resampleStepMeters: Double = 20
    /// Reject roads shorter than this (km) — too short to be a real driving road.
    nonisolated static let minRoadLengthKm: Double = 1.0
    /// Reject roads with fewer resampled points than this.
    nonisolated static let minResampledPoints = 8
    /// A near-closed short loop (start≈end) is a roundabout / parking loop, not a road.
    nonisolated static let loopRejectDistanceMeters: Double = 40
    nonisolated static let loopRejectMaxLengthKm: Double = 1.0

    // MARK: Tile cache (plan §6)
    /// Cache TTL — never re-query the same tile within this window.
    static let tileCacheTTL: TimeInterval = 7 * 24 * 3600
    /// Grid size (degrees) the search box is snapped to for cache keys (~11 km at 0.1°).
    static let tileSizeDegrees: Double = 0.1
}

/// Total distance filter options for road discovery suggestions.
enum RoadDistanceFilter: String, CaseIterable, Identifiable {
    case any = "Any"
    case short = "< 5 mi"
    case medium = "5–15 mi"
    case long = "15–30 mi"
    case epic = "30+ mi"
    case custom = "Custom"

    var id: String { rawValue }

    /// `nonisolated`: called per-way inside `RoadDiscoveryService.rank`'s off-main-actor
    /// scoring task.
    nonisolated func matches(lengthKm: Double, customTargetMiles: Double? = nil) -> Bool {
        let miles = lengthKm * 0.621371
        switch self {
        case .any:
            return true
        case .short:
            return miles < 5.0
        case .medium:
            return miles >= 5.0 && miles < 15.0
        case .long:
            return miles >= 15.0 && miles < 30.0
        case .epic:
            return miles >= 30.0
        case .custom:
            guard let target = customTargetMiles, target > 0 else { return true }
            let minMiles = target * 0.65
            let maxMiles = target * 1.35
            return miles >= minMiles && miles <= maxMiles
        }
    }
}
