import Foundation

/// Locale-aware formatting for the stats Rydr shows. Uses `Measurement` so US users see
/// miles / mph and metric users see km / km-h automatically.
enum RydrFormat {
    static func distance(_ meters: Double) -> String {
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .naturalScale
        formatter.numberFormatter.maximumFractionDigits = meters < 1000 ? 0 : 1
        return formatter.string(from: Measurement(value: meters, unit: UnitLength.meters))
    }

    static func speed(_ metersPerSecond: Double) -> String {
        let value = max(metersPerSecond, 0)
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .naturalScale
        formatter.numberFormatter.maximumFractionDigits = 0
        return formatter.string(from: Measurement(value: value, unit: UnitSpeed.metersPerSecond))
    }

    /// Elapsed time as H:MM:SS (or MM:SS under an hour).
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0).rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
