import Foundation
import SwiftData
import CoreLocation
import SwiftUI

// MARK: - Value types
//
// Track points and polyline coordinates are stored as Codable value-type arrays on
// their owning @Model rather than as separate SwiftData rows. A recorded drive can
// contain thousands of points; persisting each as its own row would be far heavier
// than encoding the array once. These structs are the schema §8 sketch, refined.

/// A single lat/lon pair. Used for road polylines.
struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    nonisolated init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    nonisolated init(_ c: CLLocationCoordinate2D) {
        self.latitude = c.latitude
        self.longitude = c.longitude
    }

    nonisolated var clLocationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// A timestamped GPS sample captured while recording a drive.
struct TrackPoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var timestamp: Date
    /// Horizontal accuracy in meters (CoreLocation convention: negative == invalid).
    var horizontalAccuracy: Double
    /// Speed in m/s (negative == invalid).
    var speed: Double
    /// Course in degrees (negative == invalid).
    var course: Double

    var coordinate: Coordinate { Coordinate(latitude: latitude, longitude: longitude) }
    var clLocationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Where a `ScenicRoute` came from. `.community` is reserved for v2 — do not populate on-device in v1.
enum RouteSource: String, Codable, Sendable {
    case algorithmic
    case curated
    // case community  // v2 only
}

// MARK: - Persisted models

/// A recorded drive: GPS track plus derived stats. Fully local.
@Model
final class DriveRecord {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    /// Timestamped coordinates, stored as an encoded value-type array (see note above).
    var points: [TrackPoint] = []
    var distanceMeters: Double = 0
    var durationSec: Double = 0
    var avgSpeed: Double = 0
    /// Stored for the summary only — never gamified (see plan §10).
    var maxSpeed: Double = 0
    /// Optional link to a Garage vehicle.
    var vehicleId: UUID?

    // Geometry-derived stats (Phase 1 perf refactor). Computed once — at save time for new
    // drives, lazily via `ensureGeometryStats` for legacy/imported ones — instead of being
    // recomputed from `points` on every SwiftUI body evaluation. `nil` means "not yet
    // computed", which SwiftData treats as a defaulted/optional property (lightweight
    // migration) and which lets us tell "unknown" apart from a legitimately straight drive
    // with 0 corners.
    var cornerCount: Int? = nil
    var hairpinCount: Int? = nil
    var sweeperCount: Int? = nil
    var twistinessScore: Double? = nil

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        points: [TrackPoint] = [],
        distanceMeters: Double = 0,
        durationSec: Double = 0,
        avgSpeed: Double = 0,
        maxSpeed: Double = 0,
        vehicleId: UUID? = nil,
        cornerCount: Int? = nil,
        hairpinCount: Int? = nil,
        sweeperCount: Int? = nil,
        twistinessScore: Double? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.points = points
        self.distanceMeters = distanceMeters
        self.durationSec = durationSec
        self.avgSpeed = avgSpeed
        self.maxSpeed = maxSpeed
        self.vehicleId = vehicleId
        self.cornerCount = cornerCount
        self.hairpinCount = hairpinCount
        self.sweeperCount = sweeperCount
        self.twistinessScore = twistinessScore
    }
}

/// A road worth driving — algorithmic or curated. One unified type (v2 adds `.community`).
@Model
final class ScenicRoute {
    var id: UUID = UUID()
    var name: String?
    var polyline: [Coordinate] = []
    var curvatureScore: Double = 0
    var lengthKm: Double = 0
    var source: RouteSource = RouteSource.algorithmic
    /// nil until the user saves this road to their Library.
    var savedAt: Date?

    // v2-only fields (communityRating, ratingCount, submittedByUserId, photoURLs) are
    // intentionally omitted here — documented in plan §8 to avoid a disruptive migration
    // later, but not built against in v1.

    init(
        id: UUID = UUID(),
        name: String? = nil,
        polyline: [Coordinate] = [],
        curvatureScore: Double = 0,
        lengthKm: Double = 0,
        source: RouteSource = .algorithmic,
        savedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.polyline = polyline
        self.curvatureScore = curvatureScore
        self.lengthKm = lengthKm
        self.source = source
        self.savedAt = savedAt
    }
}

extension DriveRecord {
    /// The recorded track as CoreLocation coordinates, for map rendering.
    var coordinates: [CLLocationCoordinate2D] {
        points.map(\.clLocationCoordinate)
    }

    /// True once all four geometry-derived stats have been computed and stored.
    var hasStoredGeometryStats: Bool {
        cornerCount != nil && hairpinCount != nil && sweeperCount != nil && twistinessScore != nil
    }

    /// The persisted geometry stats, cheap to read when present. Returns zeroed stats when
    /// not yet computed — callers that need correct numbers for a legacy drive should call
    /// `ensureGeometryStats(context:)` first (or accept the async backfill pattern used by
    /// the drives list).
    var geometryStats: DriveGeometryStats {
        guard hasStoredGeometryStats else {
            return DriveGeometryStats(totalCorners: 0, sweepingCurves: 0, hairpins: 0, twistinessScore: 0)
        }
        return DriveGeometryStats(
            totalCorners: cornerCount!,
            sweepingCurves: sweeperCount!,
            hairpins: hairpinCount!,
            twistinessScore: twistinessScore!
        )
    }

    /// Builds the full telemetry summary (including badges) from stored stats when present.
    /// Pure — does not mutate or persist anything. Falls back to a full (expensive) geometry
    /// pass if stats haven't been computed yet, so this always returns correct numbers; use
    /// `ensureGeometryStats(context:)` beforehand on a hot path to avoid paying that cost
    /// more than once.
    func telemetrySummary() -> DriveTelemetrySummary {
        let stats = hasStoredGeometryStats
            ? geometryStats
            : DriveTelemetryAnalyzer.geometryStats(points: points, distanceMeters: distanceMeters)
        return DriveTelemetryAnalyzer.summary(stats: stats, distanceMeters: distanceMeters, startedAt: startedAt)
    }

    /// Lazily backfills geometry stats for legacy/imported drives that predate this field.
    /// No-op (and cheap) once stats are already stored. Computes via the analyzer and saves.
    func ensureGeometryStats(context: ModelContext) {
        guard !hasStoredGeometryStats else { return }
        let stats = DriveTelemetryAnalyzer.geometryStats(points: points, distanceMeters: distanceMeters)
        cornerCount = stats.totalCorners
        hairpinCount = stats.hairpins
        sweeperCount = stats.sweepingCurves
        twistinessScore = stats.twistinessScore
        try? context.save()
    }
}

/// A vehicle in the local garage. No auth, no cloud.
@Model
final class Vehicle {
    var id: UUID = UUID()
    var make: String = ""
    var model: String = ""
    var year: Int?
    var trim: String?
    var drivetrain: String?
    var classTags: [String] = []
    var nickname: String?
    var colorHex: String? = nil

    init(
        id: UUID = UUID(),
        make: String = "",
        model: String = "",
        year: Int? = nil,
        trim: String? = nil,
        drivetrain: String? = nil,
        classTags: [String] = [],
        nickname: String? = nil,
        colorHex: String? = nil
    ) {
        self.id = id
        self.make = make
        self.model = model
        self.year = year
        self.trim = trim
        self.drivetrain = drivetrain
        self.classTags = classTags
        self.nickname = nickname
        self.colorHex = colorHex
    }
}

extension Vehicle {
    /// Resolved SwiftUI color for the vehicle's paint.
    var displayColor: Color {
        if let hex = colorHex, let c = Color(hex: hex) {
            return c
        }
        return Theme.accent
    }

    /// The full display title: nickname if set, else "[year] make model" (year prefix only
    /// when present). Canonical formatting shared by every screen that shows a vehicle's name.
    var displayTitle: String {
        if let nick = nickname, !nick.isEmpty { return nick }
        let yearStr = year != nil ? "\(year!) " : ""
        return "\(yearStr)\(make) \(model)"
    }

    /// The compact display title: nickname if set, else just the model — used in tight spaces
    /// like filter pills and captions.
    var displayShortTitle: String {
        if let nick = nickname, !nick.isEmpty { return nick }
        return model
    }
}
