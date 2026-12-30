import SwiftUI
import SwiftData
import MapKit
import UIKit

/// Replays a saved drive: the track on a map with an interactive time-travel scrubber,
/// speed/curvature heatmap visualization, telemetry summary, GPX export, and social postcard sharing.
struct DriveDetailView: View {
    let drive: DriveRecord

    enum MapLayer: String, CaseIterable {
        case solid = "Standard"
        case speed = "Speed"
        case curvature = "Twistiness"
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var vehicles: [Vehicle]

    @State private var confirmingDelete = false
    @State private var showingPostcard = false

    // GPX export state. The GPX XML is O(points) string-building work, so it's generated
    // lazily off the main actor the first time the user taps share (Phase 3), not eagerly on
    // appear. `gpxURL` is cached once built so repeat shares don't regenerate it.
    @State private var gpxURL: URL?
    @State private var isGeneratingGPX = false
    @State private var showingShareSheet = false

    // Playback and Scrubber States
    @State private var mapLayer: MapLayer = .solid
    @State private var scrubProgress: Double = 0.0
    @State private var isPlaying = false
    @State private var playbackRate: Double = 2.0 // 1x, 2x, 5x

    // Time-anchored playback (Phase 3): rather than a Timer mutating `scrubProgress` on a
    // fire-and-forget schedule, we record where/when the current playback segment began and
    // derive `scrubProgress` from elapsed real time * playbackRate on every animation tick
    // (driven by `playbackDriver`'s TimelineView). This is deterministic, cannot leak a timer,
    // and stops precisely on view teardown for free since the TimelineView is torn down with it.
    @State private var playbackAnchorDate: Date?
    @State private var playbackAnchorProgress: Double = 0.0

    // Computed once in `.task` (not a computed property) so scrubbing/playback — which
    // re-evaluates `body` continuously — never re-runs the O(points) geometry pass.
    @State private var telemetry = DriveTelemetrySummary(
        totalCorners: 0,
        sweepingCurves: 0,
        hairpins: 0,
        twistinessScore: 0,
        badges: []
    )

    // Heatmap segments only depend on `mapLayer`, not on scrub progress, but were being
    // rebuilt on every body evaluation. Cached here and refreshed only via `.onChange(of:)`.
    @State private var heatmapSegments: [TrackMapSegment]? = nil

    private var taggedVehicle: Vehicle? {
        guard let vid = drive.vehicleId else { return nil }
        return vehicles.first { $0.id == vid }
    }

    private var currentTrackPoint: TrackPoint? {
        guard !drive.points.isEmpty else { return nil }
        let index = min(max(Int(scrubProgress * Double(drive.points.count - 1)), 0), drive.points.count - 1)
        return drive.points[index]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TrackMapView(
                coordinates: drive.coordinates,
                segments: heatmapSegments,
                scrubbedCoordinate: currentTrackPoint?.clLocationCoordinate,
                scrubbedHeading: currentTrackPoint?.course
            )
            .ignoresSafeArea(edges: .bottom)

            // Top map overlay: Layer picker
            VStack {
                HStack {
                    Spacer()
                    layerPickerMenu
                }
                .padding(.top, 8)
                .padding(.horizontal, 16)
                Spacer()
            }

            // Bottom stack: Replay scrubber + Stats Card
            VStack(spacing: 12) {
                if drive.points.count >= 2 {
                    replayScrubberCard
                }
                statsCard
            }
            .padding(16)
        }
        .navigationTitle(drive.startedAt.formatted(.dateTime.month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        showingPostcard = true
                    } label: {
                        Image(systemName: "photo.badge.plus")
                    }

                    Button {
                        shareGPX()
                    } label: {
                        if isGeneratingGPX {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                    .disabled(isGeneratingGPX)

                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .sheet(isPresented: $showingPostcard) {
            DrivePostcardExportSheet(drive: drive, vehicle: taggedVehicle, telemetry: telemetry)
        }
        .sheet(isPresented: $showingShareSheet) {
            if let gpxURL {
                GPXActivityShareSheet(
                    url: gpxURL,
                    title: "Drive Track (\(drive.startedAt.formatted(date: .abbreviated, time: .omitted)))"
                )
            }
        }
        .confirmationDialog("Delete this drive?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Drive", role: .destructive, action: deleteDrive)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .task {
            drive.ensureGeometryStats(context: context)
            telemetry = drive.telemetrySummary()
            heatmapSegments = computeHeatmapSegments()
        }
        .onChange(of: mapLayer) {
            heatmapSegments = computeHeatmapSegments()
        }
        .onDisappear {
            stopPlayback()
        }
    }

    // MARK: - Layer Picker

    private var layerPickerMenu: some View {
        Menu {
            Picker("Map Overlay", selection: $mapLayer) {
                ForEach(MapLayer.allCases, id: \.self) { layer in
                    Label(layer.rawValue, systemImage: iconForLayer(layer)).tag(layer)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: iconForLayer(mapLayer))
                Text(mapLayer.rawValue)
                    .font(.caption.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .floatingGlass(in: Capsule(), interactive: true)
            .shadow(color: .black.opacity(0.15), radius: 4)
        }
    }

    private func iconForLayer(_ layer: MapLayer) -> String {
        switch layer {
        case .solid: return "map"
        case .speed: return "speedometer"
        case .curvature: return "waveform.path"
        }
    }

    // MARK: - Replay Scrubber Card

    private var replayScrubberCard: some View {
        VStack(spacing: 8) {
            HStack {
                Button(action: togglePlayPause) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                }

                Slider(value: $scrubProgress, in: 0...1, onEditingChanged: { editing in
                    // Dragging the scrubber pauses playback; the position under the thumb
                    // becomes the new resting `scrubProgress`, so a subsequent play resumes
                    // from exactly where the user dragged to.
                    if editing, isPlaying {
                        stopPlayback()
                    }
                })
                    .tint(Theme.featured)
                    .background(playbackDriver)

                Button {
                    cyclePlaybackRate()
                } label: {
                    Text("\(Int(playbackRate))x")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
            }

            if let point = currentTrackPoint {
                HStack {
                    Label(RydrFormat.speed(point.speed), systemImage: "speedometer")
                    Spacer()
                    let elapsed = point.timestamp.timeIntervalSince(drive.startedAt)
                    Text("+\(RydrFormat.duration(max(elapsed, 0)))")
                        .monospacedDigit()
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
    }

    // MARK: - Stats Card

    private var statsCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text(drive.startedAt.formatted(.dateTime.weekday(.wide).month().day().hour().minute()))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if let vehicle = taggedVehicle {
                    Label(vehicle.displayTitle, systemImage: "steeringwheel")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                stat(RydrFormat.distance(drive.distanceMeters), "Distance")
                stat(RydrFormat.duration(drive.durationSec), "Time")
                stat(RydrFormat.speed(drive.avgSpeed), "Avg Speed")
                stat("\(telemetry.totalCorners)", "Corners")
            }

            if !telemetry.badges.isEmpty {
                Divider().opacity(0.4)

                HStack(spacing: 8) {
                    ForEach(telemetry.badges) { badge in
                        HStack(spacing: 5) {
                            Image(systemName: badge.icon)
                            Text(badge.title)
                        }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Playback Logic
    //
    // Time-anchored, not a free-running Timer: `playbackAnchorDate`/`playbackAnchorProgress`
    // record where playback started, and `scrubProgress` is derived from real elapsed time on
    // every tick of `playbackDriver`'s TimelineView. This can't leak — a TimelineView's timing
    // is owned by SwiftUI and torn down with the view — and can't drift out of sync with
    // `isPlaying`, since the driver is paused/resumed by that same flag.

    /// Invisible driver embedded (via `.background`) under the scrubber. Ticks on every
    /// animation frame while playing and advances `scrubProgress` accordingly; produces no
    /// ticks (and costs nothing) while paused.
    private var playbackDriver: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { context in
            Color.clear
                .onChange(of: context.date) { _, newDate in
                    advancePlayback(to: newDate)
                }
        }
    }

    private func togglePlayPause() {
        if isPlaying {
            stopPlayback()
        } else {
            startPlayback()
        }
    }

    private func startPlayback() {
        if scrubProgress >= 0.99 {
            scrubProgress = 0.0
        }
        playbackAnchorDate = Date()
        playbackAnchorProgress = scrubProgress
        isPlaying = true
    }

    private func stopPlayback() {
        isPlaying = false
        playbackAnchorDate = nil
    }

    /// Advances `scrubProgress` to match `date`, at the same overall cadence as the original
    /// timer (which advanced `1 / max(points.count, 20)` of the track every 0.1s at 1x).
    private func advancePlayback(to date: Date) {
        guard isPlaying, let anchorDate = playbackAnchorDate else { return }
        let elapsed = date.timeIntervalSince(anchorDate)
        let progressPerSecond = (10.0 / max(Double(drive.points.count), 20.0)) * playbackRate
        let progress = playbackAnchorProgress + elapsed * progressPerSecond

        if progress >= 1.0 {
            scrubProgress = 1.0
            stopPlayback()
        } else {
            scrubProgress = progress
        }
    }

    private func cyclePlaybackRate() {
        if playbackRate == 1.0 {
            playbackRate = 2.0
        } else if playbackRate == 2.0 {
            playbackRate = 5.0
        } else {
            playbackRate = 1.0
        }

        if isPlaying {
            // Re-anchor at the current instant/position so the new rate takes effect going
            // forward, rather than being applied retroactively to the elapsed time since the
            // last anchor (which would cause a visible jump).
            playbackAnchorDate = Date()
            playbackAnchorProgress = scrubProgress
        }
    }

    private func deleteDrive() {
        context.delete(drive)
        try? context.save()
        dismiss()
    }

    // MARK: - GPX Share

    /// Generates (if needed) and presents the drive's GPX file for sharing. Generation happens
    /// off the main actor on first tap only; subsequent taps reuse the cached `gpxURL`.
    private func shareGPX() {
        if gpxURL != nil {
            showingShareSheet = true
            return
        }

        // Snapshot the Sendable value data we need before hopping off the main actor — the
        // DriveRecord model itself must stay on the main actor.
        let points = drive.points
        let startedAt = drive.startedAt

        isGeneratingGPX = true
        Task {
            let url = await Task.detached(priority: .userInitiated) {
                GPXService.exportDriveToTemporaryFile(points: points, startedAt: startedAt)
            }.value
            isGeneratingGPX = false
            if let url {
                gpxURL = url
                showingShareSheet = true
            }
        }
    }

    // MARK: - Heatmap Generator

    /// Builds the map heatmap segments for the current `mapLayer`. O(points) — called only
    /// from `.task` (initial load) and `.onChange(of: mapLayer)`, never from `body`, since it
    /// does not depend on `scrubProgress` and would otherwise re-run on every scrub tick.
    private func computeHeatmapSegments() -> [TrackMapSegment]? {
        guard mapLayer != .solid, drive.points.count >= 4 else { return nil }

        var segments: [TrackMapSegment] = []
        let points = drive.points
        let chunkSize = max(points.count / 60, 2)

        for i in stride(from: 0, to: points.count - 1, by: chunkSize) {
            let endIndex = min(i + chunkSize + 1, points.count)
            let slice = Array(points[i..<endIndex])
            guard slice.count >= 2 else { continue }

            let coords = slice.map(\.clLocationCoordinate)
            let color: Color

            switch mapLayer {
            case .speed:
                let avgSpeed = slice.reduce(0) { $0 + max($1.speed, 0) } / Double(slice.count)
                let topSpeed = max(drive.maxSpeed, 1)
                let ratio = min(max(avgSpeed / topSpeed, 0), 1)
                // Cool cyan (0.55) to bright hot coral (0.02)
                color = Color(hue: 0.55 * (1 - ratio), saturation: 0.85, brightness: 0.95)

            case .curvature:
                // Check local turn delta across slice
                var deltaSum = 0.0
                for j in 1..<slice.count {
                    let d = GeoMath.normalizeHeadingDelta(slice[j].course - slice[j - 1].course)
                    deltaSum += abs(d)
                }
                let ratio = min(max(deltaSum / 40.0, 0), 1)
                color = Theme.curvatureColor(forNormalizedScore: ratio)

            case .solid:
                color = Theme.accent
            }

            segments.append(TrackMapSegment(id: i, coordinates: coords, color: color))
        }

        return segments
    }
}

// MARK: - GPX Share Sheet

/// Thin UIKit wrapper around `UIActivityViewController`, used instead of `ShareLink` so the
/// system share sheet can be presented the instant the (lazily generated) GPX file is ready,
/// with no extra tap on an intermediate `ShareLink` control.
private struct GPXActivityShareSheet: UIViewControllerRepresentable {
    let url: URL
    let title: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [GPXShareItem(url: url, title: title)], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Supplies the share sheet's title/subject, matching the text previously shown via
/// `SharePreview("Drive Track (...)")`.
private final class GPXShareItem: NSObject, UIActivityItemSource {
    let url: URL
    let title: String

    init(url: URL, title: String) {
        self.url = url
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        url
    }

    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        url
    }

    func activityViewController(_ activityViewController: UIActivityViewController, subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        title
    }
}
