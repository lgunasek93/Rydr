import Foundation
import CoreMotion
import Observation
import UIKit

/// Observes real-time lateral and longitudinal acceleration forces (G-forces)
/// using CoreMotion's device motion sensor.
@Observable
final class MotionService {
    private let motionManager = CMMotionManager()

    /// Current lateral G-force (-1.0 to 1.0 approx; negative = left turn, positive = right turn).
    private(set) var lateralG: Double = 0.0

    /// Current longitudinal G-force (negative = braking, positive = acceleration).
    private(set) var longitudinalG: Double = 0.0

    /// Peak lateral G-force achieved during the current drive.
    private(set) var peakLateralG: Double = 0.0

    /// The interface orientation the Cockpit HUD is currently presented in. CoreMotion always
    /// reports `userAcceleration` in the DEVICE's own frame (x = short edge, y = long edge),
    /// but the HUD supports landscape for dash/vent mounts, so the device's x/y axes end up
    /// rotated 90° relative to the car. The HUD (CockpitHUDView) keeps this in sync with the
    /// active `UIWindowScene`; we remap raw acceleration into the car's lateral/longitudinal
    /// frame based on it. Defaults to `.portrait` if never set.
    var interfaceOrientation: UIInterfaceOrientation = .portrait

    private var isUpdating = false

    init() {}

    func startUpdates() {
        guard !isUpdating, motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0 // 30Hz smooth updates
        isUpdating = true

        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }

            // Resolve device-frame userAcceleration into the car's lateral/longitudinal frame
            // before filtering, so the low-pass and peak tracking below always operate on
            // car-relative axes regardless of mount orientation.
            let (rawLateral, rawLongitudinal) = self.carFrameAcceleration(motion.userAcceleration)

            // Low-pass filter for smooth gauge movement
            let alpha = 0.2
            self.lateralG = (self.lateralG * (1.0 - alpha)) + (rawLateral * alpha)
            self.longitudinalG = (self.longitudinalG * (1.0 - alpha)) + (rawLongitudinal * alpha)

            let currentAbsLateral = abs(self.lateralG)
            if currentAbsLateral > self.peakLateralG {
                self.peakLateralG = currentAbsLateral
            }
        }
    }

    /// Maps raw device-frame `userAcceleration` onto the car's lateral/longitudinal frame,
    /// preserving the sign convention documented on `lateralG`/`longitudinalG` (negative
    /// lateral = left turn, positive = right turn; negative longitudinal = braking, positive =
    /// accelerating) no matter how the phone is mounted.
    ///
    /// In portrait, device x/y already line up with car left-right/fore-aft. Rotating the
    /// device 90° into landscape swaps which device axis reads which car axis, and rotating it
    /// the other way around flips the sign of that swap — so each landscape case both swaps
    /// x/y and negates exactly one of them to keep "right turn positive" / "accelerating
    /// positive" true in the new orientation. portraitUpsideDown keeps the same axes as
    /// portrait but negates both, since the phone is mirrored top-to-bottom and left-to-right.
    private func carFrameAcceleration(_ accel: CMAcceleration) -> (lateral: Double, longitudinal: Double) {
        switch interfaceOrientation {
        case .portrait:
            return (accel.x, accel.y)
        case .landscapeLeft:
            return (-accel.y, accel.x)
        case .landscapeRight:
            return (accel.y, -accel.x)
        case .portraitUpsideDown:
            return (-accel.x, -accel.y)
        default:
            // .unknown or any future case: fall back to the portrait mapping.
            return (accel.x, accel.y)
        }
    }

    func stopUpdates() {
        guard isUpdating else { return }
        motionManager.stopDeviceMotionUpdates()
        isUpdating = false
    }

    func resetPeak() {
        peakLateralG = 0.0
    }
}
