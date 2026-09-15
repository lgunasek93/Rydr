import Foundation
import CoreLocation
import Observation

/// Thin wrapper over `CLLocationManager` handling permissions and the raw location stream.
/// Recording logic (gating, stats, persistence) lives in `DriveRecorder` — this class only
/// speaks CoreLocation. Background configuration follows plan §11.
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    private(set) var authorizationStatus: CLAuthorizationStatus

    /// Delivered for each batch of fixes while updating. Set by the recorder.
    /// Not observed — kept out of the @Observable tracking to avoid churn.
    @ObservationIgnored var onLocations: (([CLLocation]) -> Void)?

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        // iOS has no "foreground service"; correct background behavior comes from these
        // flags plus the UIBackgroundModes=location plist entry.
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .automotiveNavigation
        // Low-power default while idle; raised to BestForNavigation only during recording.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDeniedOrRestricted: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    /// Ask for "When In Use" first — never demand "Always" up front (plan §11).
    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// Escalate to "Always" — only call when the user actually starts a recording.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// Begin high-accuracy background updates. Requires at least When-In-Use auth and the
    /// background-location plist entry, or `allowsBackgroundLocationUpdates` throws.
    func startUpdates() {
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    /// Stop updates and drop back to a low-power state to save battery.
    func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocations?(locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient "unable to get a fix yet" errors are normal, especially in canyons.
        // Denial is surfaced via authorization status instead, so nothing to do here.
    }
}
