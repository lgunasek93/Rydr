import SwiftUI
import CoreLocation
import UIKit

/// Full-screen high-contrast Cockpit HUD optimized for dashboard/vent car mounts.
/// Features oversized typography, live compass, trip telemetry, and lateral G-meter.
struct CockpitHUDView: View {
    let recorder: DriveRecorder
    let vehicleTitle: String?
    let onStop: () -> Void
    let onDismiss: () -> Void

    @State private var motionService = MotionService()

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                Color.black.ignoresSafeArea()

                if isLandscape {
                    landscapeLayout
                } else {
                    portraitLayout
                }
            }
        }
        .onAppear {
            motionService.startUpdates()
            syncInterfaceOrientation()
            // Needed for `orientationDidChangeNotification` to actually fire below.
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        }
        .onDisappear {
            motionService.stopUpdates()
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        // `UIDevice.orientationDidChangeNotification` fires for every physical rotation,
        // including landscapeLeft <-> landscapeRight (which a GeometryReader width/height
        // comparison alone can't distinguish, since both report the same size). Unlike the
        // deprecated `UIApplication.didChangeStatusBarOrientationNotification`, this notification
        // itself isn't deprecated — we only use it as a "re-check now" signal, though; the actual
        // orientation value is read from the active UIWindowScene, not from `UIDevice.orientation`.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            syncInterfaceOrientation()
        }
    }

    /// Resolves the current interface orientation from the active `UIWindowScene` (rather than
    /// the deprecated `UIDevice.orientation`) and feeds it to `motionService` so the G-meter
    /// reads the correct car-frame axes for the current mount orientation.
    private func syncInterfaceOrientation() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        motionService.interfaceOrientation = scene?.interfaceOrientation ?? .portrait
    }

    // MARK: - Landscape Dashboard Layout

    private var landscapeLayout: some View {
        HStack(spacing: 24) {
            // Left Column: Compass & Trip Stats
            VStack(alignment: .leading, spacing: 14) {
                topHeaderRow

                Spacer()

                HStack(spacing: 16) {
                    hudStatTile(
                        value: RydrFormat.distance(recorder.distanceMeters),
                        label: "TRIP DISTANCE"
                    )

                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let elapsed = recorder.startedAt.map { Date().timeIntervalSince($0) } ?? 0
                        hudStatTile(
                            value: RydrFormat.duration(elapsed),
                            label: "DRIVE TIME"
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Center Column: Oversized Speedometer Hero
            VStack(spacing: 4) {
                Spacer()
                Text(RydrFormat.speed(recorder.currentSpeed))
                    .font(.system(size: 88, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .contentTransition(.numericText())

                Text(speedUnitLabel)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.5))

                Spacer()
            }
            .frame(maxWidth: .infinity)

            // Right Column: G-Meter & Stop Button
            VStack(spacing: 16) {
                Spacer()

                GMeterView(
                    lateralG: motionService.lateralG,
                    longitudinalG: motionService.longitudinalG,
                    peakLateralG: motionService.peakLateralG
                )

                Spacer()

                Button(action: onStop) {
                    Label("Finish Drive", systemImage: "stop.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Theme.recording, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(24)
    }

    // MARK: - Portrait Cockpit Layout

    private var portraitLayout: some View {
        VStack(spacing: 24) {
            topHeaderRow

            Spacer()

            // Oversized Speedometer
            VStack(spacing: 4) {
                Text(RydrFormat.speed(recorder.currentSpeed))
                    .font(.system(size: 84, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .contentTransition(.numericText())

                Text(speedUnitLabel)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.5))
            }

            // G-Meter
            GMeterView(
                lateralG: motionService.lateralG,
                longitudinalG: motionService.longitudinalG,
                peakLateralG: motionService.peakLateralG
            )

            // Trip Distance & Time
            HStack(spacing: 16) {
                hudStatTile(
                    value: RydrFormat.distance(recorder.distanceMeters),
                    label: "TRIP"
                )

                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let elapsed = recorder.startedAt.map { Date().timeIntervalSince($0) } ?? 0
                    hudStatTile(
                        value: RydrFormat.duration(elapsed),
                        label: "TIME"
                    )
                }
            }

            Spacer()

            // Stop Engine Button
            Button(action: onStop) {
                Label("Finish Drive", systemImage: "stop.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.recording, in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .padding(20)
    }

    // MARK: - Shared UI Elements

    private var topHeaderRow: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.recording)
                    .frame(width: 8, height: 8)
                Text("COCKPIT HUD")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.7))
            }

            if let vehicle = vehicleTitle {
                Text("·")
                    .foregroundStyle(.white.opacity(0.3))
                Text(vehicle.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.featured)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.4))
            }
            .buttonStyle(.plain)
        }
    }

    private func hudStatTile(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
    }

    private var speedUnitLabel: String {
        Locale.current.measurementSystem == .metric ? "KM / H" : "MPH"
    }
}
