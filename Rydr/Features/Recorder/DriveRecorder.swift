import Foundation
import CoreLocation
import SwiftData
import Observation

/// Owns an in-progress recording: consumes fixes from `LocationService`, applies
/// point-quality gating, accumulates live stats, and persists a `DriveRecord` on stop.
@Observable
final class DriveRecorder {
    enum State {
        case idle
        case recording
    }

    private(set) var state: State = .idle
    private(set) var points: [TrackPoint] = []
    private(set) var distanceMeters: Double = 0
    private(set) var startedAt: Date?
    /// Speed of the last accepted fix (m/s). Shown modestly — never gamified (plan §10).
    private(set) var currentSpeed: Double = 0
    /// Stored on the saved record for the summary only; not surfaced live.
    private(set) var maxSpeed: Double = 0
    /// Horizontal accuracy of the last accepted fix — drives a simple signal-quality hint.
    private(set) var lastFixAccuracy: Double?

    @ObservationIgnored private var lastAccepted: CLLocation?
    @ObservationIgnored private let location: LocationService
    @ObservationIgnored private let gate = PointGate()

    init(location: LocationService) {
        self.location = location
        self.location.onLocations = { [weak self] locations in
            self?.ingest(locations)
        }
    }

    var isRecording: Bool { state == .recording }

    /// Begin a new recording. Escalates to Always auth if we only have When-In-Use.
    func start() {
        guard state == .idle else { return }
        if location.authorizationStatus == .authorizedWhenInUse {
            location.requestAlways()
        }
        points = []
        distanceMeters = 0
        maxSpeed = 0
        currentSpeed = 0
        lastFixAccuracy = nil
        lastAccepted = nil
        startedAt = Date()
        state = .recording
        location.startUpdates()
    }

    /// Stop recording and persist the drive. Returns the saved record, or nil if the
    /// recording was too short to be worth keeping.
    @discardableResult
    func stopAndSave(context: ModelContext, vehicleId: UUID? = nil) -> DriveRecord? {
        guard state == .recording, let startedAt else {
            state = .idle
            return nil
        }
        location.stopUpdates()
        state = .idle

        let ended = Date()
        let duration = ended.timeIntervalSince(startedAt)
        guard points.count >= 2, distanceMeters > 0 else { return nil }

        let avg = duration > 0 ? distanceMeters / duration : 0
        // Compute the expensive geometry pass once, up front, and store it — every other
        // reader (Garage totals, the detail view, the saved-summary sheet) then reads these
        // stored numbers instead of re-walking the polyline on every redraw.
        let geometry = DriveTelemetryAnalyzer.geometryStats(points: points, distanceMeters: distanceMeters)
        let record = DriveRecord(
            startedAt: startedAt,
            endedAt: ended,
            points: points,
            distanceMeters: distanceMeters,
            durationSec: duration,
            avgSpeed: avg,
            maxSpeed: maxSpeed,
            vehicleId: vehicleId,
            cornerCount: geometry.totalCorners,
            hairpinCount: geometry.hairpins,
            sweeperCount: geometry.sweepingCurves,
            twistinessScore: geometry.twistinessScore
        )
        context.insert(record)
        try? context.save()
        return record
    }

    /// Discard an in-progress recording without saving.
    func cancel() {
        location.stopUpdates()
        state = .idle
        points = []
        distanceMeters = 0
        startedAt = nil
        lastAccepted = nil
    }

    // MARK: - Ingestion & gating

    private func ingest(_ locations: [CLLocation]) {
        guard state == .recording else { return }
        let now = Date()
        for loc in locations where gate.accepts(loc, previous: lastAccepted, now: now) {
            if let last = lastAccepted {
                distanceMeters += loc.distance(from: last)
            }
            let speed = loc.speed >= 0 ? loc.speed : 0
            currentSpeed = speed
            maxSpeed = max(maxSpeed, speed)
            lastFixAccuracy = loc.horizontalAccuracy
            points.append(
                TrackPoint(
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,
                    timestamp: loc.timestamp,
                    horizontalAccuracy: loc.horizontalAccuracy,
                    speed: loc.speed,
                    course: loc.course
                )
            )
            lastAccepted = loc
        }
    }
}
