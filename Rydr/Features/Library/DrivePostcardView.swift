import SwiftUI
import CoreLocation
import UIKit

/// Minimalist vector shape rendering a GPS track polyline fitted within a canvas.
struct RoutePathShape: Shape {
    let coordinates: [CLLocationCoordinate2D]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard coordinates.count >= 2 else { return path }

        var minLat = coordinates[0].latitude
        var maxLat = coordinates[0].latitude
        var minLon = coordinates[0].longitude
        var maxLon = coordinates[0].longitude

        for c in coordinates {
            minLat = min(minLat, c.latitude)
            maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude)
            maxLon = max(maxLon, c.longitude)
        }

        let deltaLat = max(maxLat - minLat, 0.0001)
        let deltaLon = max(maxLon - minLon, 0.0001)

        // Keep aspect ratio
        let padding: CGFloat = 20
        let drawWidth = rect.width - (padding * 2)
        let drawHeight = rect.height - (padding * 2)

        let scaleX = drawWidth / CGFloat(deltaLon)
        let scaleY = drawHeight / CGFloat(deltaLat)
        let scale = min(scaleX, scaleY)

        let offsetX = rect.midX - (CGFloat(deltaLon) * scale) / 2
        let offsetY = rect.midY - (CGFloat(deltaLat) * scale) / 2

        func point(for coord: CLLocationCoordinate2D) -> CGPoint {
            let x = offsetX + CGFloat(coord.longitude - minLon) * scale
            // Flip Y because latitudes increase upwards
            let y = offsetY + CGFloat(maxLat - coord.latitude) * scale
            return CGPoint(x: x, y: y)
        }

        path.move(to: point(for: coordinates[0]))
        for i in 1..<coordinates.count {
            path.addLine(to: point(for: coordinates[i]))
        }

        return path
    }
}

/// Aesthetic, shareable automotive postcard generated from a completed drive.
/// Formatted cleanly for social sharing (Instagram Stories, Messages, Photos).
struct DrivePostcardView: View {
    let drive: DriveRecord
    let vehicle: Vehicle?
    let telemetry: DriveTelemetrySummary

    var body: some View {
        VStack(spacing: 0) {
            // Top Header: Brand & Date
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "steeringwheel")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.orange)
                    Text("RYDR")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .tracking(3)
                        .foregroundStyle(.white)
                }

                Spacer()

                Text(drive.startedAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            // Vehicle Badge (if attached)
            if let v = vehicle {
                HStack(spacing: 6) {
                    Image(systemName: "car.side.fill")
                        .font(.caption2)
                    Text(v.displayTitle.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.15), in: Capsule())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 10)
            }

            Spacer(minLength: 8)

            // Route Polyline Artwork
            ZStack {
                // Subtle background grid lines
                GeometryReader { geo in
                    Path { p in
                        let step: CGFloat = 30
                        for x in stride(from: 0, through: geo.size.width, by: step) {
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: geo.size.height))
                        }
                        for y in stride(from: 0, through: geo.size.height, by: step) {
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                    }
                    .stroke(Color.white.opacity(0.04), lineWidth: 1)
                }

                // Glowing outer track
                RoutePathShape(coordinates: drive.coordinates)
                    .stroke(
                        Color.orange.opacity(0.4),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
                    )
                    .blur(radius: 6)

                // Crisp vector route
                RoutePathShape(coordinates: drive.coordinates)
                    .stroke(
                        LinearGradient(
                            colors: [.orange, .red],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
                    )
            }
            .frame(height: 240)
            .padding(.horizontal, 20)

            Spacer(minLength: 8)

            // Telemetry Metric Tiles
            HStack(spacing: 10) {
                metricCell(
                    value: RydrFormat.distance(drive.distanceMeters),
                    label: "DISTANCE",
                    icon: "road.lanes"
                )
                metricCell(
                    value: RydrFormat.duration(drive.durationSec),
                    label: "TIME",
                    icon: "clock"
                )
                metricCell(
                    value: "\(telemetry.totalCorners)",
                    label: "CORNERS",
                    icon: "arrow.triangle.turn.up.right.diamond"
                )
            }
            .padding(.horizontal, 20)

            // Earned Badges Row
            if !telemetry.badges.isEmpty {
                HStack(spacing: 8) {
                    ForEach(telemetry.badges.prefix(3)) { badge in
                        HStack(spacing: 5) {
                            Image(systemName: badge.icon)
                                .font(.caption2)
                            Text(badge.title)
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.1), in: Capsule())
                    }
                }
                .padding(.top, 14)
                .padding(.horizontal, 20)
            }

            // Footer watermark
            Text("LOGGED WITH RYDR")
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.3))
                .padding(.vertical, 20)
        }
        .frame(width: 340, height: 500)
        .background(
            LinearGradient(
                colors: [Color(white: 0.12), Color(white: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
    }

    private func metricCell(value: String, label: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Radius.small))
    }

}

/// Sheet presenting the Drive Postcard with instant ImageRenderer export and sharing.
struct DrivePostcardExportSheet: View {
    let drive: DriveRecord
    let vehicle: Vehicle?
    let telemetry: DriveTelemetrySummary

    @Environment(\.dismiss) private var dismiss
    @State private var renderedImage: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()

                DrivePostcardView(drive: drive, vehicle: vehicle, telemetry: telemetry)

                Spacer()

                if let image = renderedImage {
                    ShareLink(
                        item: Image(uiImage: image),
                        preview: SharePreview("Rydr Drive Postcard", image: Image(uiImage: image))
                    ) {
                        Label("Share Postcard", systemImage: "square.and.arrow.up.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.orange)
                    .padding(.horizontal, 24)
                } else {
                    ProgressView("Preparing Postcard…")
                }
            }
            .padding(.bottom, 16)
            .background(Color(white: 0.04).ignoresSafeArea())
            .navigationTitle("Drive Postcard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .task {
                renderPostcard()
            }
        }
    }

    @MainActor
    private func renderPostcard() {
        let view = DrivePostcardView(drive: drive, vehicle: vehicle, telemetry: telemetry)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3.0 // High resolution for crisp export
        if let uiImage = renderer.uiImage {
            self.renderedImage = uiImage
        }
    }
}
