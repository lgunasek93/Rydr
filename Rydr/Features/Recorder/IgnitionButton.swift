import SwiftUI
import UIKit

/// Automotive-inspired push-to-start ignition button with multi-stage haptic feedback,
/// brushed metallic bezel, and pulsing LED indicator.
struct IgnitionButton: View {
    let isRecording: Bool
    let onStart: () -> Void
    let onStop: () -> Void

    @State private var isPressed = false
    @State private var haloPulsing = false

    private let rigidFeedback = UIImpactFeedbackGenerator(style: .rigid)
    private let heavyFeedback = UIImpactFeedbackGenerator(style: .heavy)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    var body: some View {
        Button(action: handleAction) {
            ZStack {
                // Outer glow / halo when active or ready
                Circle()
                    .fill(isRecording ? Color.red.opacity(0.25) : Color.accentColor.opacity(0.15))
                    .frame(width: 140, height: 140)
                    .scaleEffect(haloPulsing ? 1.08 : 0.96)
                    .opacity(haloPulsing ? 0.8 : 0.4)
                    .animation(
                        .easeInOut(duration: 1.6).repeatForever(autoreverses: true),
                        value: haloPulsing
                    )

                // Brushed metal outer bezel ring
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                Color(white: 0.85),
                                Color(white: 0.45),
                                Color(white: 0.95),
                                Color(white: 0.40),
                                Color(white: 0.85)
                            ],
                            center: .center
                        ),
                        lineWidth: 5
                    )
                    .frame(width: 124, height: 124)
                    .shadow(color: .black.opacity(0.3), radius: 6, x: 0, y: 3)

                // Bezel shadow ring
                Circle()
                    .fill(Color(white: 0.15))
                    .frame(width: 114, height: 114)

                // Main button surface
                Circle()
                    .fill(
                        RadialGradient(
                            colors: isRecording
                                ? [Color.red, Color(red: 0.65, green: 0.05, blue: 0.05)]
                                : [Color(white: 0.28), Color(white: 0.12)],
                            center: .center,
                            startRadius: 5,
                            endRadius: 50
                        )
                    )
                    .frame(width: 104, height: 104)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(isRecording ? 0.35 : 0.15), lineWidth: 1.5)
                    )
                    .shadow(color: isRecording ? Color.red.opacity(0.5) : .black.opacity(0.4), radius: isPressed ? 2 : 5, y: isPressed ? 1 : 3)

                // Button label & icon
                VStack(spacing: 3) {
                    Image(systemName: isRecording ? "stop.fill" : "power")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(isRecording ? .white : Color.accentColor)

                    Text("ENGINE")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .tracking(1.8)
                        .foregroundStyle(Color.white.opacity(0.9))

                    Text(isRecording ? "STOP" : "START")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(isRecording ? Color.white : Color.accentColor)
                }

                // LED Status Dot
                Circle()
                    .fill(isRecording ? Color.red : Color.green)
                    .frame(width: 6, height: 6)
                    .offset(y: -36)
                    .shadow(color: isRecording ? .red : .green, radius: 4)
            }
            .scaleEffect(isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isPressed)
        }
        .buttonStyle(PlainButtonStyle())
        .onAppear {
            rigidFeedback.prepare()
            heavyFeedback.prepare()
            haloPulsing = true
        }
    }

    private func handleAction() {
        if isRecording {
            // Checkered flag stop haptics
            notificationFeedback.notificationOccurred(.success)
            onStop()
        } else {
            // Simulated starter crank haptic sequence
            isPressed = true
            Task { @MainActor in
                // Quick starter motor turns
                rigidFeedback.impactOccurred(intensity: 0.6)
                try? await Task.sleep(nanoseconds: 70_000_000)
                rigidFeedback.impactOccurred(intensity: 0.8)
                try? await Task.sleep(nanoseconds: 70_000_000)
                rigidFeedback.impactOccurred(intensity: 1.0)
                try? await Task.sleep(nanoseconds: 90_000_000)

                // Engine fires up!
                heavyFeedback.impactOccurred(intensity: 1.0)
                isPressed = false
                onStart()
            }
        }
    }
}
