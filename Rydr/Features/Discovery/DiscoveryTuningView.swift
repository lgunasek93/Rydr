import SwiftUI

/// Reusable view providing user controls for road discovery tuning parameters:
/// Search Radius, Minimum Twisty Score, Minimum Speed Limit, Total Distance Filter, and Neighborhood Road filtering.
struct DiscoveryTuningView: View {
    @AppStorage("tuning_searchRadiusMeters") private var searchRadiusMeters: Double = DiscoveryTuning.defaultSearchRadiusMeters
    @AppStorage("tuning_minCurvatureScore") private var minCurvatureScore: Double = DiscoveryTuning.defaultMinCurvatureScore
    @AppStorage("tuning_minSpeedMph") private var minSpeedMph: Int = DiscoveryTuning.defaultMinSpeedMph
    @AppStorage("tuning_excludeNeighborhoodRoads") private var excludeNeighborhoodRoads: Bool = DiscoveryTuning.defaultExcludeNeighborhoodRoads
    @AppStorage("tuning_distanceFilter") private var distanceFilterRaw: String = DiscoveryTuning.defaultDistanceFilterRaw
    @AppStorage("tuning_customDistanceMiles") private var customDistanceMiles: Double = DiscoveryTuning.defaultCustomDistanceMiles

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Search Radius")
                Spacer()
                Text("\(Int(searchRadiusMeters / 1000)) km (\(Int((searchRadiusMeters / 1609.34).rounded())) mi)")
                    .foregroundStyle(.secondary)
            }
            Slider(value: $searchRadiusMeters, in: 10_000...35_000, step: 5_000)
        }
        .padding(.vertical, 4)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Minimum Twisty Score")
                Spacer()
                Text("\(Int(minCurvatureScore)) (\(twistinessLabel(minCurvatureScore)))")
                    .foregroundStyle(.secondary)
            }
            Slider(value: $minCurvatureScore, in: 25...80, step: 5)
        }
        .padding(.vertical, 4)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Minimum Road Speed")
                Spacer()
                Text(minSpeedLabel(minSpeedMph))
                    .foregroundStyle(.secondary)
            }
            Picker("Minimum Road Speed", selection: $minSpeedMph) {
                ForEach(DiscoveryTuning.speedLimitOptions, id: \.self) { speed in
                    Text(minSpeedLabel(speed)).tag(speed)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.vertical, 4)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Total Distance")
                Spacer()
                Text(distanceFilterText)
                    .foregroundStyle(.secondary)
            }
            Picker("Total Distance", selection: $distanceFilterRaw) {
                ForEach(RoadDistanceFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter.rawValue)
                }
            }
            .pickerStyle(.segmented)

            if distanceFilterRaw == RoadDistanceFilter.custom.rawValue {
                VStack(spacing: 4) {
                    HStack {
                        Text("Target Distance:")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(customDistanceMiles)) mi (\(Int(customDistanceMiles * 1.60934)) km)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.accent)
                    }
                    Slider(value: $customDistanceMiles, in: 5...60, step: 5)
                        .tint(Theme.accent)
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)

        Toggle("Exclude Neighborhood Roads", isOn: $excludeNeighborhoodRoads)

        Button("Reset Tuning to Defaults") {
            searchRadiusMeters = DiscoveryTuning.defaultSearchRadiusMeters
            minCurvatureScore = DiscoveryTuning.defaultMinCurvatureScore
            minSpeedMph = DiscoveryTuning.defaultMinSpeedMph
            excludeNeighborhoodRoads = DiscoveryTuning.defaultExcludeNeighborhoodRoads
            distanceFilterRaw = DiscoveryTuning.defaultDistanceFilterRaw
            customDistanceMiles = DiscoveryTuning.defaultCustomDistanceMiles
        }
        .font(.subheadline)
        .padding(.vertical, 2)
    }

    private var distanceFilterText: String {
        if distanceFilterRaw == RoadDistanceFilter.custom.rawValue {
            return "\(Int(customDistanceMiles)) mi"
        }
        return distanceFilterRaw
    }

    private func twistinessLabel(_ score: Double) -> String {
        if score >= 60 { return "Technical" }
        if score >= 40 { return "Balanced" }
        return "Broad"
    }

    private func minSpeedLabel(_ speed: Int) -> String {
        speed == 0 ? "Any" : "\(speed)+ mph"
    }
}
