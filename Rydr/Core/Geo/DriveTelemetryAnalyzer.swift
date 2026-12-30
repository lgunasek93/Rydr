import Foundation
import CoreLocation

/// Analysis of cornering, geometry, and achievements derived from a recorded drive.
struct DriveTelemetrySummary: Equatable {
    var totalCorners: Int
    var sweepingCurves: Int
    var hairpins: Int
    var twistinessScore: Double
    var badges: [EnthusiastBadge]
}

/// The expensive, geometry-derived half of a drive's telemetry: corner counts and
/// twistiness. O(points) to compute (resamples the polyline and walks bearings), so this
/// is meant to be computed once (at save time, or lazily for legacy drives) and persisted
/// on `DriveRecord` rather than recomputed on every SwiftUI body evaluation.
struct DriveGeometryStats: Codable, Equatable {
    var totalCorners: Int
    var sweepingCurves: Int
    var hairpins: Int
    var twistinessScore: Double
}

/// A playful enthusiast badge awarded for driving accomplishments.
struct EnthusiastBadge: Identifiable, Hashable {
    var id: String
    var title: String
    var icon: String
    var description: String
    var badgeColor: String // e.g. "orange", "blue", "green", "purple"
}

enum DriveTelemetryAnalyzer {
    /// Analyzes a recorded drive or route to extract corner counts, curvature score, and badges.
    /// Convenience entry point that runs the full (expensive) geometry pass and the cheap
    /// badge evaluation together. Prefer calling `geometryStats` once (e.g. at save time) and
    /// `summary(stats:distanceMeters:startedAt:)` on every redraw instead — see those methods.
    static func analyze(
        points: [TrackPoint],
        distanceMeters: Double,
        startedAt: Date? = nil
    ) -> DriveTelemetrySummary {
        let stats = geometryStats(points: points, distanceMeters: distanceMeters)
        return summary(stats: stats, distanceMeters: distanceMeters, startedAt: startedAt)
    }

    /// Analyzes coordinate geometry.
    static func analyze(
        coordinates: [Coordinate],
        distanceMeters: Double,
        startedAt: Date? = nil
    ) -> DriveTelemetrySummary {
        let stats = geometryStats(coordinates: coordinates, distanceMeters: distanceMeters)
        return summary(stats: stats, distanceMeters: distanceMeters, startedAt: startedAt)
    }

    /// The expensive half: resamples the full polyline (haversine per point) and walks
    /// bearings to count/classify corners. O(points) — call this once per drive (at save
    /// time, or lazily to backfill a legacy drive) and persist the result rather than
    /// re-running it on every SwiftUI body evaluation.
    static func geometryStats(
        points: [TrackPoint],
        distanceMeters: Double
    ) -> DriveGeometryStats {
        guard points.count >= 4 else {
            return DriveGeometryStats(totalCorners: 0, sweepingCurves: 0, hairpins: 0, twistinessScore: 0)
        }

        let coords = points.map(\.coordinate)
        return geometryStats(coordinates: coords, distanceMeters: distanceMeters)
    }

    /// The expensive half, over raw coordinates. See `geometryStats(points:distanceMeters:)`.
    static func geometryStats(
        coordinates: [Coordinate],
        distanceMeters: Double
    ) -> DriveGeometryStats {
        // Resample points to 15m intervals to filter noise
        let resampled = GeoMath.resample(coordinates, step: 15)
        guard resampled.count >= 3 else {
            return DriveGeometryStats(totalCorners: 0, sweepingCurves: 0, hairpins: 0, twistinessScore: 0)
        }

        var headings: [Double] = []
        headings.reserveCapacity(resampled.count - 1)
        for i in 1..<resampled.count {
            headings.append(GeoMath.bearing(resampled[i - 1], resampled[i]))
        }

        var totalAbsDelta = 0.0
        var totalCorners = 0
        var hairpins = 0
        var sweepers = 0

        var currentCornerDelta = 0.0
        var currentCornerSign = 0

        for i in 1..<headings.count {
            let delta = GeoMath.normalizeHeadingDelta(headings[i] - headings[i - 1])
            let absDelta = abs(delta)
            totalAbsDelta += absDelta

            let sign = delta > 2.0 ? 1 : (delta < -2.0 ? -1 : 0)

            if sign != 0 {
                if currentCornerSign == 0 || currentCornerSign == sign {
                    currentCornerSign = sign
                    currentCornerDelta += absDelta
                } else {
                    // Inflection point: commit the previous corner
                    classifyCorner(
                        delta: currentCornerDelta,
                        totalCorners: &totalCorners,
                        hairpins: &hairpins,
                        sweepers: &sweepers
                    )
                    currentCornerSign = sign
                    currentCornerDelta = absDelta
                }
            } else if abs(currentCornerDelta) > 0 {
                // Moving straight for a bit: commit corner if accumulated enough
                if currentCornerDelta >= 20 {
                    classifyCorner(
                        delta: currentCornerDelta,
                        totalCorners: &totalCorners,
                        hairpins: &hairpins,
                        sweepers: &sweepers
                    )
                    currentCornerDelta = 0
                    currentCornerSign = 0
                }
            }
        }

        if currentCornerDelta >= 20 {
            classifyCorner(
                delta: currentCornerDelta,
                totalCorners: &totalCorners,
                hairpins: &hairpins,
                sweepers: &sweepers
            )
        }

        let lengthKm = distanceMeters > 0 ? distanceMeters / 1000 : GeoMath.polylineLength(coordinates) / 1000
        let score = lengthKm > 0.1 ? totalAbsDelta / lengthKm : 0

        return DriveGeometryStats(
            totalCorners: totalCorners,
            sweepingCurves: sweepers,
            hairpins: hairpins,
            twistinessScore: score
        )
    }

    /// The cheap half: O(1) given already-computed geometry stats. Derives `lengthKm` from
    /// `distanceMeters` and evaluates badges. Safe to call on every redraw.
    static func summary(
        stats: DriveGeometryStats,
        distanceMeters: Double,
        startedAt: Date? = nil
    ) -> DriveTelemetrySummary {
        let lengthKm = distanceMeters > 0 ? distanceMeters / 1000 : 0

        let badges = evaluateBadges(
            totalCorners: stats.totalCorners,
            hairpins: stats.hairpins,
            distanceKm: lengthKm,
            twistinessScore: stats.twistinessScore,
            startedAt: startedAt
        )

        return DriveTelemetrySummary(
            totalCorners: stats.totalCorners,
            sweepingCurves: stats.sweepingCurves,
            hairpins: stats.hairpins,
            twistinessScore: stats.twistinessScore,
            badges: badges
        )
    }

    private static func classifyCorner(
        delta: Double,
        totalCorners: inout Int,
        hairpins: inout Int,
        sweepers: inout Int
    ) {
        guard delta >= 22.0 else { return }
        totalCorners += 1
        if delta >= 75.0 {
            hairpins += 1
        } else {
            sweepers += 1
        }
    }

    private static func evaluateBadges(
        totalCorners: Int,
        hairpins: Int,
        distanceKm: Double,
        twistinessScore: Double,
        startedAt: Date?
    ) -> [EnthusiastBadge] {
        var badges: [EnthusiastBadge] = []

        if totalCorners >= 30 {
            badges.append(
                EnthusiastBadge(
                    id: "corner_carver",
                    title: "Corner Carver",
                    icon: "point.topleft.down.to.point.bottomright.curvepath",
                    description: "Carved over 30 corners in a single session",
                    badgeColor: "orange"
                )
            )
        }

        if hairpins >= 3 {
            badges.append(
                EnthusiastBadge(
                    id: "hairpin_hero",
                    title: "Hairpin Hero",
                    icon: "arrow.triangle.swap",
                    description: "Navigated 3+ tight switchbacks",
                    badgeColor: "red"
                )
            )
        }

        if twistinessScore >= 120 {
            badges.append(
                EnthusiastBadge(
                    id: "dragon_slayer",
                    title: "Dragon Tamer",
                    icon: "flame.fill",
                    description: "Conquered a high-intensity twisty route",
                    badgeColor: "purple"
                )
            )
        }

        if distanceKm >= 50 {
            badges.append(
                EnthusiastBadge(
                    id: "marathon_rydr",
                    title: "Grand Tourer",
                    icon: "road.lanes",
                    description: "Logged over 50 kilometers on open roads",
                    badgeColor: "blue"
                )
            )
        }

        if let date = startedAt {
            let hour = Calendar.current.component(.hour, from: date)
            let weekday = Calendar.current.component(.weekday, from: date)

            // Golden Hour: 5-7 AM or 6-8 PM approx
            if (hour >= 5 && hour <= 7) || (hour >= 18 && hour <= 20) {
                badges.append(
                    EnthusiastBadge(
                        id: "golden_hour",
                        title: "Golden Hour Cruiser",
                        icon: "sun.horizon.fill",
                        description: "Caught the sunrise or golden dusk light",
                        badgeColor: "yellow"
                    )
                )
            } else if hour >= 21 || hour <= 4 {
                badges.append(
                    EnthusiastBadge(
                        id: "night_runner",
                        title: "Midnight Runner",
                        icon: "moon.stars.fill",
                        description: "Scenic run under the stars",
                        badgeColor: "indigo"
                    )
                )
            }

            // Weekend drive: 1 is Sunday, 7 is Saturday
            if weekday == 1 || weekday == 7 {
                badges.append(
                    EnthusiastBadge(
                        id: "weekend_escape",
                        title: "Sunday Special",
                        icon: "sparkles",
                        description: "Pure weekend driving therapy",
                        badgeColor: "green"
                    )
                )
            }
        }

        return badges
    }
}
