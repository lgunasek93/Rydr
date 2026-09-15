import SwiftUI

/// Lightweight app-wide styling. Kept intentionally small — no design system, just the
/// handful of tokens the feature screens share. Framing is scenic/recreational (plan §10).
enum Theme {
    /// Primary accent. Ties to the asset catalog `AccentColor` so system controls match.
    static let accent = Color.accentColor

    /// Score ramp for discovery results (cool = gentle, warm = twisty). Used from Milestone 3.
    static func curvatureColor(forNormalizedScore t: Double) -> Color {
        let clamped = min(max(t, 0), 1)
        // Blend green -> yellow -> red.
        return Color(
            hue: 0.33 * (1 - clamped),   // 0.33 (green) down to 0.0 (red)
            saturation: 0.85,
            brightness: 0.95
        )
    }

    /// Color for a road given its score within the current results' range.
    static func curvatureColor(score: Double, in range: ClosedRange<Double>) -> Color {
        let span = range.upperBound - range.lowerBound
        let t = span > 0 ? (score - range.lowerBound) / span : 1
        return curvatureColor(forNormalizedScore: t)
    }

    /// Distinct tint for curated "Featured" routes so they read differently from
    /// algorithmic results on the map (plan §6 step 6). Used from Milestone 4.
    static let featured = Color.orange
}

extension View {
    /// Standard content inset used by the empty feature screens.
    func rydrScreenPadding() -> some View {
        self.padding(.horizontal, 24)
    }
}
