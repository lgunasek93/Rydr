import SwiftUI

/// Analog-inspired G-Force crosshair meter displaying real-time lateral cornering dynamics.
struct GMeterView: View {
    let lateralG: Double
    let longitudinalG: Double
    let peakLateralG: Double

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Outer bezel
                Circle()
                    .stroke(Color.white.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 130, height: 130)

                // Concentric reference rings (0.3G, 0.6G, 1.0G)
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    .frame(width: 90, height: 90)

                Circle()
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    .frame(width: 50, height: 50)

                // Crosshair axes
                Path { p in
                    p.move(to: CGPoint(x: 65, y: 5))
                    p.addLine(to: CGPoint(x: 65, y: 125))
                    p.move(to: CGPoint(x: 5, y: 65))
                    p.addLine(to: CGPoint(x: 125, y: 65))
                }
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                .frame(width: 130, height: 130)

                // Axis Labels
                Text("L")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .offset(x: -56)

                Text("R")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .offset(x: 56)

                // The moving G-Force Orb
                let clampedLat = min(max(lateralG, -1.0), 1.0)
                let clampedLong = min(max(longitudinalG, -1.0), 1.0)
                let maxOffset: CGFloat = 52

                Circle()
                    .fill(orbColor(intensity: abs(clampedLat)))
                    .frame(width: 16, height: 16)
                    .shadow(color: orbColor(intensity: abs(clampedLat)).opacity(0.8), radius: 8)
                    .offset(
                        x: CGFloat(clampedLat) * maxOffset,
                        y: CGFloat(-clampedLong) * maxOffset
                    )
                    .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.7), value: lateralG)
            }
            .frame(width: 130, height: 130)

            // Dynamic readouts
            HStack(spacing: 12) {
                Text(String(format: "%.2f G", abs(lateralG)))
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)

                Text("·")
                    .foregroundStyle(.white.opacity(0.3))

                Text(String(format: "PEAK %.2f", peakLateralG))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.featured)
            }
        }
        .padding(12)
        .background(Color(white: 0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.medium)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func orbColor(intensity: Double) -> Color {
        if intensity > 0.6 {
            return .red
        } else if intensity > 0.35 {
            return .orange
        } else {
            return .green
        }
    }
}
