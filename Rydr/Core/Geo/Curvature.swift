import Foundation

/// Result of scoring a road's geometry for twistiness.
struct CurvatureResult: Equatable {
    /// Total absolute heading change per km (degrees/km). Higher = twistier. The rank key.
    var score: Double
    var lengthKm: Double
    /// Sign changes in heading delta per km — rewards flowing roads over one sharp corner.
    var inflectionsPerKm: Double
    /// Largest single heading change (degrees) — helps spot hairpin/U-turn spikes.
    var maxSingleTurn: Double
    /// Whether this road passed the junk filters and should be ranked at all.
    var isValid: Bool

    nonisolated static let invalid = CurvatureResult(
        score: 0, lengthKm: 0, inflectionsPerKm: 0, maxSingleTurn: 0, isValid: false
    )
}

/// Curvature scoring (plan §7). Resamples to fixed spacing, then measures how much the
/// heading changes per km. No elevation — curvature only for v1 — but the entry point
/// leaves room for an `elevationWeight` later without a rewrite.
///
/// `nonisolated` throughout so `RoadDiscoveryService.rank` can call this from its detached,
/// off-main-actor scoring task without hopping back to the main actor per way.
enum Curvature {
    /// Score a raw OSM way polyline. `step` and thresholds come from `DiscoveryTuning`.
    nonisolated static func score(
        _ raw: [Coordinate],
        step: Double = DiscoveryTuning.resampleStepMeters
    ) -> CurvatureResult {
        let points = GeoMath.resample(raw, step: step)
        guard points.count >= 3 else { return .invalid }

        // Headings between consecutive resampled points.
        var headings: [Double] = []
        headings.reserveCapacity(points.count - 1)
        for i in 1..<points.count {
            headings.append(GeoMath.bearing(points[i - 1], points[i]))
        }

        var totalAbsDelta = 0.0
        var maxTurn = 0.0
        var inflections = 0
        var previousSign = 0
        for i in 1..<headings.count {
            let delta = GeoMath.normalizeHeadingDelta(headings[i] - headings[i - 1])
            let magnitude = abs(delta)
            totalAbsDelta += magnitude
            maxTurn = max(maxTurn, magnitude)
            // Ignore sub-degree wiggle when counting direction changes.
            let sign = delta > 1 ? 1 : (delta < -1 ? -1 : 0)
            if sign != 0 {
                if previousSign != 0 && sign != previousSign { inflections += 1 }
                previousSign = sign
            }
        }

        let lengthKm = GeoMath.polylineLength(points) / 1000
        guard lengthKm > 0 else { return .invalid }

        let score = totalAbsDelta / lengthKm
        let inflectionsPerKm = Double(inflections) / lengthKm

        let isValid = lengthKm >= DiscoveryTuning.minRoadLengthKm
            && points.count >= DiscoveryTuning.minResampledPoints
            && !isTightLoop(points, lengthKm: lengthKm)

        return CurvatureResult(
            score: score,
            lengthKm: lengthKm,
            inflectionsPerKm: inflectionsPerKm,
            maxSingleTurn: maxTurn,
            isValid: isValid
        )
    }

    /// A short polyline whose start and end nearly coincide is a roundabout / parking loop,
    /// not a driving road — reject it (plan §7 step 5).
    nonisolated private static func isTightLoop(_ points: [Coordinate], lengthKm: Double) -> Bool {
        guard let first = points.first, let last = points.last else { return false }
        return lengthKm <= DiscoveryTuning.loopRejectMaxLengthKm
            && GeoMath.distance(first, last) < DiscoveryTuning.loopRejectDistanceMeters
    }
}
