import SwiftUI
import UIKit

/// App-wide automotive themes inspired by racing heritage and classic cockpit gauges.
enum AppTheme: String, CaseIterable, Identifiable {
    case phoenix = "Phoenix Crimson"
    case midnightRally = "Midnight Rally"
    case britishRacingGreen = "Racing Green"
    case rivieraBlue = "Riviera Blue"

    var id: String { rawValue }

    var accentColor: Color {
        switch self {
        case .phoenix:
            return Color.red
        case .midnightRally:
            return Color(red: 1.0, green: 0.65, blue: 0.0) // Classic BMW/Porsche amber
        case .britishRacingGreen:
            return Color(red: 0.05, green: 0.45, blue: 0.25) // BRG
        case .rivieraBlue:
            return Color(red: 0.0, green: 0.65, blue: 0.95) // Riviera
        }
    }

    var iconName: String {
        switch self {
        case .phoenix: return "flame.fill"
        case .midnightRally: return "moon.stars.fill"
        case .britishRacingGreen: return "flag.checkered"
        case .rivieraBlue: return "water.waves"
        }
    }
}

/// Vehicle exterior paint presets representing iconic automotive colors.
struct PaintPreset: Identifiable, Hashable {
    var id: String { hex }
    var name: String
    var hex: String

    var color: Color {
        Color(hex: hex) ?? .red
    }
}

/// App-wide styling and color system.
enum Theme {
    static var activeTheme: AppTheme {
        let raw = UserDefaults.standard.string(forKey: "app_theme") ?? AppTheme.phoenix.rawValue
        return AppTheme(rawValue: raw) ?? .phoenix
    }

    /// Primary accent derived from the active theme.
    static var accent: Color {
        activeTheme.accentColor
    }

    /// Score ramp for discovery results (cool = gentle, warm = twisty).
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

    /// Warm highlight tone. Used for curated "Featured" routes, replay cursors, peak-stat
    /// callouts, and "road character" chips — deliberately distinct from `accent` so featured
    /// content stands apart from whichever instrument theme is active. Centralized here so the
    /// dozens of former `.orange` literals are now one intentional, changeable token.
    static let featured = Color.orange

    /// Live-recording indicator tone. Semantic red — intentionally *not* themed, matching the
    /// system-wide "recording"/"stop" convention. Used for the in-progress track, the recording
    /// dot, and the Finish Drive control.
    static let recording = Color.red

    /// Primary call-to-action fill, derived from the active theme accent so the main CTA
    /// (Start Drive) honors the instrument theme instead of being a hardcoded red.
    static var primaryActionGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accent.adjustingBrightness(by: 0.80)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Standard corner-radius scale. Three tiers replace the former ad-hoc 10–24 literals so
    /// containers read as one system. Every deviation from an old value is ≤ 2pt.
    enum Radius {
        /// Chips, compact tiles, small controls (was 10–12).
        static let small: CGFloat = 12
        /// Cards, buttons, sheet inner panels (was 14–18).
        static let medium: CGFloat = 16
        /// Large containers: bottom drawer, hero cards, postcard (was 20–24).
        static let large: CGFloat = 22
    }

    /// Iconic automotive paint presets for vehicle customization.
    static let vehiclePaints: [PaintPreset] = [
        PaintPreset(name: "Guards Red", hex: "DF1B1F"),
        PaintPreset(name: "Racing Green", hex: "0B4F35"),
        PaintPreset(name: "Riviera Blue", hex: "00A3E0"),
        PaintPreset(name: "Speed Yellow", hex: "FFCC00"),
        PaintPreset(name: "Nardo Grey", hex: "73787E"),
        PaintPreset(name: "Obsidian Black", hex: "1E1E1E"),
        PaintPreset(name: "Chalk White", hex: "E5E4DE")
    ]
}

extension Color {
    /// Initializes a Color from a 6-character hex string (e.g. "DF1B1F" or "#DF1B1F").
    init?(hex: String) {
        var cleanHex = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleanHex.hasPrefix("#") {
            cleanHex.removeFirst()
        }
        guard cleanHex.count == 6, let rgbValue = UInt64(cleanHex, radix: 16) else {
            return nil
        }
        self.init(
            red: Double((rgbValue & 0xFF0000) >> 16) / 255.0,
            green: Double((rgbValue & 0x00FF00) >> 8) / 255.0,
            blue: Double(rgbValue & 0x0000FF) / 255.0
        )
    }
}

extension Color {
    /// Returns a copy with brightness scaled by `factor` in HSB space (< 1 darkens, > 1
    /// lightens). Used to derive a gradient stop from a single theme accent.
    func adjustingBrightness(by factor: CGFloat) -> Color {
        let ui = UIColor(self)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        return Color(
            hue: Double(h),
            saturation: Double(s),
            brightness: Double(max(0, min(b * factor, 1))),
            opacity: Double(a)
        )
    }
}

extension View {
    /// Standard content inset used by feature screens.
    func rydrScreenPadding() -> some View {
        self.padding(.horizontal, 24)
    }

    /// Background for floating map-overlay chrome (brand pill, settings button, layer picker):
    /// Liquid Glass on iOS 26+, `.regularMaterial` on earlier releases. Pass `interactive: true`
    /// for controls so the glass reacts to touch.
    @ViewBuilder
    func floatingGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
    }
}
