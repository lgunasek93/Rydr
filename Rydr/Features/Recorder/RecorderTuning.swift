import Foundation

/// Point-quality gating thresholds for the recorder. Deliberately simple — no Kalman
/// filter in v1 (plan §3), just reject junk fixes. Collected here so they're easy to tune.
enum RecorderTuning {
    /// Reject fixes worse than this horizontal accuracy (meters). Negative accuracy is
    /// always rejected (CoreLocation's "invalid" sentinel).
    static let maxHorizontalAccuracy: Double = 50

    /// Reject fixes older than this (seconds). Guards against the stale cached location
    /// CoreLocation often delivers immediately after `startUpdatingLocation()`.
    static let maxFixAge: TimeInterval = 5

    /// Reject a fix implying a speed above this vs. the last accepted point (m/s).
    /// 90 m/s ≈ 324 km/h ≈ 201 mph — beyond any real road drive, so it's a GPS glitch.
    static let maxPlausibleSpeed: Double = 90

    /// Drop near-duplicate fixes closer than this to the last accepted point (meters)
    /// when they arrive in quick succession — keeps a parked phone from accumulating drift.
    static let minPointSpacing: Double = 4
}
