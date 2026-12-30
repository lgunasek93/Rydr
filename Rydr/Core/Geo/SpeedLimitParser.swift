import Foundation

/// Parsed or estimated speed limit for an OSM road.
struct SpeedEstimate: Equatable, Hashable, Codable {
    let mph: Int
    let isEstimated: Bool
}

/// Parses OpenStreetMap speed limit tags and resolves baseline speeds for road classes.
///
/// `nonisolated` throughout so `RoadDiscoveryService.rank` can call this from its detached,
/// off-main-actor scoring task without hopping back to the main actor per way.
enum SpeedLimitParser {
    /// Baseline speeds (mph) by OSM highway classification when no explicit `maxspeed` is tagged.
    nonisolated static func defaultSpeed(for highway: String) -> Int {
        switch highway.lowercased() {
        case "motorway", "motorway_link":
            return 65
        case "trunk", "trunk_link":
            return 60
        case "primary", "primary_link":
            return 55
        case "secondary", "secondary_link":
            return 45
        case "tertiary", "tertiary_link":
            return 35
        case "unclassified":
            return 25
        case "residential", "living_street":
            return 20
        default:
            return 25
        }
    }

    /// Parses an OSM `maxspeed` string (e.g. "45 mph", "55", "80 km/h", "signals") or falls back
    /// to the default speed for the highway class if missing or unparseable.
    nonisolated static func parse(maxspeed: String?, highway: String) -> SpeedEstimate {
        guard let raw = maxspeed?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return SpeedEstimate(mph: defaultSpeed(for: highway), isEstimated: true)
        }

        // Special OSM tags
        if raw == "none" {
            return SpeedEstimate(mph: 75, isEstimated: false)
        }
        if raw == "walk" {
            return SpeedEstimate(mph: 5, isEstimated: false)
        }

        let isMph = raw.contains("mph")
        let isKmh = raw.contains("km/h") || raw.contains("kmh") || raw.contains("kph")

        let digits = raw.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        if let first = digits.first, let value = Double(first), value > 0 {
            if isMph {
                return SpeedEstimate(mph: Int(value.rounded()), isEstimated: false)
            } else if isKmh {
                let mph = (value * 0.621371).rounded()
                return SpeedEstimate(mph: max(5, Int(mph)), isEstimated: false)
            } else {
                // If no unit is specified:
                // Values > 65 are almost certainly km/h (e.g. 70, 80, 90, 100, 120).
                // Values <= 65 in common driving roads: in North America, often tagged as raw mph numbers (35, 45, 55).
                let mph: Int
                if value > 65 {
                    mph = Int((value * 0.621371).rounded())
                } else {
                    mph = Int(value.rounded())
                }
                return SpeedEstimate(mph: max(5, mph), isEstimated: false)
            }
        }

        return SpeedEstimate(mph: defaultSpeed(for: highway), isEstimated: true)
    }
}
