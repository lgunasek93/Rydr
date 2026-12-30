import SwiftUI
import MapKit
import SwiftData

/// Unified road preview wrapper for Algorithmic, Featured, or Saved routes (Milestone 5).
enum RoadPreviewItem: Identifiable, Hashable {
    case discovered(DiscoveredRoad)
    case featured(FeaturedRoute)
    case saved(ScenicRoute)

    var id: String {
        switch self {
        case .discovered(let r): return "discovered_\(r.id)"
        case .featured(let r): return "featured_\(r.id)"
        case .saved(let r): return "saved_\(r.id.uuidString)"
        }
    }

    var name: String {
        switch self {
        case .discovered(let r): return r.displayName
        case .featured(let r): return r.name
        case .saved(let r): return r.name ?? "Unnamed Road"
        }
    }

    var coordinates: [Coordinate] {
        switch self {
        case .discovered(let r): return r.coordinates
        case .featured(let r): return r.coordinates
        case .saved(let r): return r.polyline
        }
    }

    var clCoordinates: [CLLocationCoordinate2D] {
        coordinates.map(\.clLocationCoordinate)
    }

    var curvatureScore: Double {
        switch self {
        case .discovered(let r): return r.curvatureScore
        case .featured(let r): return r.curvatureScore
        case .saved(let r): return r.curvatureScore
        }
    }

    var lengthKm: Double {
        switch self {
        case .discovered(let r): return r.lengthKm
        case .featured(let r): return r.lengthKm
        case .saved(let r): return r.lengthKm
        }
    }

    var blurb: String? {
        switch self {
        case .featured(let r): return r.blurb
        default: return nil
        }
    }

    var speedBadgeText: String? {
        switch self {
        case .discovered(let r): return r.speedBadgeText
        default: return nil
        }
    }

    var region: String? {
        switch self {
        case .featured(let r): return r.region
        default: return nil
        }
    }

    var isFeatured: Bool {
        switch self {
        case .featured: return true
        case .saved(let r): return r.source == .curated
        case .discovered: return false
        }
    }
}

/// Sheet showing road preview, stats, MapKit turn-by-turn navigation to start, Library bookmarking,
/// and GPX sharing (Milestone 5).
struct RoadPreviewSheet: View {
    let item: RoadPreviewItem
    var onNavigate: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var savedRoutes: [ScenicRoute]

    @State private var gpxFileURL: URL?

    private var existingSavedRoute: ScenicRoute? {
        savedRoutes.first { saved in
            if case .saved(let r) = item, saved.id == r.id { return true }
            return saved.name == item.name && abs(saved.lengthKm - item.lengthKm) < 0.1
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Static Mini map (non-scrollable)
                TrackMapView(
                    coordinates: item.clCoordinates,
                    strokeColor: item.isFeatured ? Theme.featured : Theme.accent,
                    isInteractive: false
                )
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium))
                .padding(.horizontal, 16)
                .padding(.top, 8)

                // Details & Actions
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerSection
                        statsSection
                        roadAnatomySection

                        if let blurb = item.blurb, !blurb.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("About This Road")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(blurb)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
                        }

                        actionButtons
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("Road Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .task {
                gpxFileURL = GPXService.exportRouteToTemporaryFile(
                    name: item.name,
                    coordinates: item.coordinates
                )
            }
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if item.isFeatured {
                    Label("Featured Route", systemImage: "star.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.featured, in: Capsule())
                } else {
                    Label("Discovered Road", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }

                if let region = item.region {
                    Text(region)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(item.name)
                .font(.title2.weight(.bold))
        }
    }

    private var statsSection: some View {
        HStack(spacing: 12) {
            statTile(
                RydrFormat.distance(item.lengthKm * 1000),
                label: "Length",
                systemImage: "arrow.triangle.turn.up.right.diamond"
            )
            statTile(
                "\(Int(item.curvatureScore))",
                label: curvatureLabel(item.curvatureScore),
                systemImage: "waveform.path"
            )
            if let speed = item.speedBadgeText {
                statTile(
                    speed,
                    label: "Speed",
                    systemImage: "speedometer"
                )
            }
        }
    }

    private func statTile(_ value: String, label: String, systemImage: String) -> some View {
        VStack(spacing: 4) {
            Label(value, systemImage: systemImage)
                .font(.title3.weight(.bold))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
    }

    private func curvatureLabel(_ score: Double) -> String {
        if score > 150 { return "Very Twisty" }
        if score > 80 { return "Flowing Curves" }
        return "Gentle Twists"
    }

    private var anatomy: DriveTelemetrySummary {
        DriveTelemetryAnalyzer.analyze(
            coordinates: item.coordinates,
            distanceMeters: item.lengthKm * 1000
        )
    }

    private var roadAnatomySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("ROAD CHARACTER", systemImage: "sparkles")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(gradeLabel(item.curvatureScore))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.featured)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.featured.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 8) {
                if anatomy.totalCorners > 0 {
                    anatomyChip(
                        icon: "arrow.triangle.turn.up.right.diamond",
                        text: "\(anatomy.totalCorners) Turns"
                    )
                }
                if anatomy.hairpins > 0 {
                    anatomyChip(
                        icon: "arrow.triangle.swap",
                        text: "\(anatomy.hairpins) Hairpins"
                    )
                }
                if anatomy.sweepingCurves > 0 {
                    anatomyChip(
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        text: "\(anatomy.sweepingCurves) Sweepers"
                    )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
    }

    private func anatomyChip(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private func gradeLabel(_ score: Double) -> String {
        if score >= 200 { return "Grade 5 · Technical Pass" }
        if score >= 120 { return "Grade 4 · Winding Canyon" }
        if score >= 75 { return "Grade 3 · Flowing Sweepers" }
        if score >= 40 { return "Grade 2 · Gentle Twists" }
        return "Grade 1 · Scenic Cruise"
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            // Navigate Button
            Button(action: navigateToStart) {
                Label("Navigate to Start", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.accent)

            HStack(spacing: 12) {
                // Save / Unsave
                Button(action: toggleSave) {
                    HStack {
                        Image(systemName: existingSavedRoute != nil ? "bookmark.fill" : "bookmark")
                        Text(existingSavedRoute != nil ? "Saved" : "Save Road")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(existingSavedRoute != nil ? .green : .primary)
                .controlSize(.large)

                // Share GPX
                if let gpxFileURL {
                    ShareLink(
                        item: gpxFileURL,
                        preview: SharePreview(item.name, image: Image(systemName: "road.lanes"))
                    ) {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Export GPX")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
        .padding(.top, 6)
    }

    // MARK: - Actions

    private func navigateToStart() {
        guard let start = item.clCoordinates.first else { return }
        let placemark = MKPlacemark(coordinate: start)
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = "\(item.name) (Start)"
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
        onNavigate?()
    }

    private func toggleSave() {
        if let existing = existingSavedRoute {
            context.delete(existing)
        } else {
            let route = ScenicRoute(
                name: item.name,
                polyline: item.coordinates,
                curvatureScore: item.curvatureScore,
                lengthKm: item.lengthKm,
                source: item.isFeatured ? .curated : .algorithmic,
                savedAt: Date()
            )
            context.insert(route)
        }
        try? context.save()
    }
}
