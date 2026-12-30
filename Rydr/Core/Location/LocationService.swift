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
    /// Most recent fix seen, from either continuous updates or a one-shot request.
    private(set) var latestLocation: CLLocation?

    /// Delivered for each batch of fixes while updating. Set by the recorder.
    /// Not observed — kept out of the @Observable tracking to avoid churn.
    @ObservationIgnored var onLocations: (([CLLocation]) -> Void)?

    /// Pending one-shot `currentLocation()` awaiters.
    @ObservationIgnored private var locationContinuations: [CheckedContinuation<CLLocation, Error>] = []

    /// Pending one-shot `requestAuthorization()` awaiters.
    @ObservationIgnored private var authorizationContinuations: [CheckedContinuation<CLAuthorizationStatus, Never>] = []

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

    /// Requests "When In Use" authorization and suspends until the user responds, resolving
    /// to the resulting status. If already decided, returns immediately without prompting —
    /// callers that need to act on the *outcome* of a `.notDetermined` prompt (e.g. proceeding
    /// with discovery only once authorized) should use this instead of the fire-and-forget
    /// `requestWhenInUse()`, which leaves nothing to await the delegate callback.
    func requestAuthorization() async -> CLAuthorizationStatus {
        guard authorizationStatus == .notDetermined else { return authorizationStatus }
        manager.requestWhenInUseAuthorization()
        return await withCheckedContinuation { continuation in
            authorizationContinuations.append(continuation)
        }
    }

    private func resolveAuthorizationContinuations(with status: CLAuthorizationStatus) {
        guard !authorizationContinuations.isEmpty else { return }
        let pending = authorizationContinuations
        authorizationContinuations.removeAll()
        for continuation in pending {
            continuation.resume(returning: status)
        }
    }

    /// Escalate to "Always" — only call when the user actually starts a recording.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// One-shot current location, for discovery ("near me"). Returns a recent cached fix if
    /// one is fresh, otherwise requests a single fix. Requires location authorization.
    func currentLocation(maxAge: TimeInterval = 15) async throws -> CLLocation {
        if let latestLocation, Date().timeIntervalSince(latestLocation.timestamp) < maxAge {
            return latestLocation
        }
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.requestLocation()
        return try await withCheckedThrowingContinuation { continuation in
            locationContinuations.append(continuation)
        }
    }

    private func resolveContinuations(with result: Result<CLLocation, Error>) {
        guard !locationContinuations.isEmpty else { return }
        let pending = locationContinuations
        locationContinuations.removeAll()
        for continuation in pending {
            continuation.resume(with: result)
        }
    }

    /// Begin high-accuracy background updates. Requires at least When-In-Use auth and the
    /// background-location plist entry, or `allowsBackgroundLocationUpdates` throws.
    func startUpdates() {
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        let backgroundModes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        if backgroundModes.contains("location") {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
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
        resolveAuthorizationContinuations(with: authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last {
            latestLocation = last
            resolveContinuations(with: .success(last))
        }
        onLocations?(locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient "unable to get a fix yet" errors are normal, especially in canyons.
        // Denial is surfaced via authorization status. Only fail pending one-shot awaiters.
        resolveContinuations(with: .failure(error))
    }
}
