import Foundation
import CoreLocation

/// Pure point-quality gate used by the recorder. No state and no Kalman filter (plan §3) —
/// it just rejects fixes that would corrupt the track. Kept pure (a plain function of its
/// inputs) so the gating rules can be verified deterministically.
struct PointGate {
    var maxHorizontalAccuracy: Double = RecorderTuning.maxHorizontalAccuracy
    var maxFixAge: TimeInterval = RecorderTuning.maxFixAge
    var maxPlausibleSpeed: Double = RecorderTuning.maxPlausibleSpeed
    var minPointSpacing: Double = RecorderTuning.minPointSpacing

    /// Whether `candidate` should be accepted into the track, given the last accepted fix
    /// `previous` (nil for the first point) and the current time `now`.
    func accepts(_ candidate: CLLocation, previous: CLLocation?, now: Date = Date()) -> Bool {
        // Invalid or poor accuracy (negative accuracy is CoreLocation's "invalid" sentinel).
        guard candidate.horizontalAccuracy >= 0,
              candidate.horizontalAccuracy <= maxHorizontalAccuracy else {
            return false
        }
        // Stale cached fix — common right after startUpdatingLocation().
        if now.timeIntervalSince(candidate.timestamp) > maxFixAge {
            return false
        }
        if let previous {
            let dt = candidate.timestamp.timeIntervalSince(previous.timestamp)
            guard dt > 0 else { return false }            // out-of-order / duplicate
            let distance = candidate.distance(from: previous)
            if distance / dt > maxPlausibleSpeed { return false }   // impossible jump
            if distance < minPointSpacing && dt < 1.5 { return false } // near-duplicate
        }
        return true
    }
}
