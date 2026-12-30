import Foundation

/// Pure spherical-geometry helpers used by curvature scoring and polyline resampling.
/// Everything here is a plain function of its inputs so it can be verified deterministically.
///
/// Marked `nonisolated` throughout: the project defaults new declarations to `@MainActor`
/// isolation (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`), but these are pure math functions
/// called from `Curvature.score` inside `RoadDiscoveryService.rank`, which runs off the main
/// actor on a detached task. Without `nonisolated` here, every call would hop back to the
/// main actor, serializing the whole scoring loop onto the UI thread again.
enum GeoMath {
    nonisolated static let earthRadiusMeters = 6_371_000.0

    nonisolated static func toRadians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    nonisolated static func toDegrees(_ radians: Double) -> Double { radians * 180 / .pi }

    /// Great-circle (haversine) distance in meters.
    nonisolated static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = toRadians(a.latitude)
        let lat2 = toRadians(b.latitude)
        let dLat = lat2 - lat1
        let dLon = toRadians(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2)
              + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusMeters * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, in degrees [0, 360).
    nonisolated static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = toRadians(a.latitude)
        let lat2 = toRadians(b.latitude)
        let dLon = toRadians(b.longitude - a.longitude)
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (toDegrees(atan2(y, x)) + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Linear interpolation between two coordinates. Fine for the short (<50 m) segments
    /// resampling produces; great-circle interpolation would be overkill here.
    nonisolated static func interpolate(from a: Coordinate, to b: Coordinate, fraction: Double) -> Coordinate {
        Coordinate(
            latitude: a.latitude + (b.latitude - a.latitude) * fraction,
            longitude: a.longitude + (b.longitude - a.longitude) * fraction
        )
    }

    /// Normalize a heading difference into [-180, 180], handling the 360° wraparound.
    nonisolated static func normalizeHeadingDelta(_ delta: Double) -> Double {
        var x = delta.truncatingRemainder(dividingBy: 360)
        if x > 180 { x -= 360 }
        if x < -180 { x += 360 }
        return x
    }

    /// Total length of a polyline in meters.
    nonisolated static func polylineLength(_ points: [Coordinate]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for i in 1..<points.count {
            total += distance(points[i - 1], points[i])
        }
        return total
    }

    /// Resample a polyline to a fixed spacing (meters) via linear interpolation along its
    /// length. OSM node spacing is wildly uneven, so all curvature math runs on the
    /// resampled points, never the raw nodes (plan §7).
    nonisolated static func resample(_ points: [Coordinate], step: Double) -> [Coordinate] {
        guard points.count >= 2, step > 0 else { return points }

        // Cumulative distance to each input vertex.
        var cumulative: [Double] = [0]
        cumulative.reserveCapacity(points.count)
        for i in 1..<points.count {
            cumulative.append(cumulative[i - 1] + distance(points[i - 1], points[i]))
        }
        let total = cumulative.last ?? 0
        guard total > 0 else { return points }

        var output: [Coordinate] = []
        var target = 0.0
        var segment = 1
        while target <= total {
            while segment < points.count && cumulative[segment] < target { segment += 1 }
            if segment >= points.count { break }
            let d0 = cumulative[segment - 1]
            let d1 = cumulative[segment]
            let segLen = d1 - d0
            let fraction = segLen > 0 ? (target - d0) / segLen : 0
            output.append(interpolate(from: points[segment - 1], to: points[segment], fraction: fraction))
            target += step
        }
        // Always include the true endpoint if the last sample fell short of it.
        if let last = output.last, distance(last, points[points.count - 1]) > step * 0.25 {
            output.append(points[points.count - 1])
        }
        return output
    }
}
