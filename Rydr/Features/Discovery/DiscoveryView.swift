import SwiftUI
import MapKit
import CoreLocation

/// Algorithmic road discovery (Milestone 3): finds twisty roads near you, ranks them by
/// curvature, and renders them on the map colored by score. Curated "Featured" routes
/// merge in at Milestone 4; tap-to-navigate arrives at Milestone 5.
struct DiscoveryView: View {
    @State private var location = LocationService()
    @State private var service = RoadDiscoveryService()
    @State private var camera: MapCameraPosition = .region(Self.defaultRegion)
    @State private var selected: DiscoveredRoad?
    @State private var isWorking = false
    @State private var showResults = false

    private static let defaultRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 33.45, longitude: -112.07), // Phoenix
        span: MKCoordinateSpan(latitudeDelta: 0.6, longitudeDelta: 0.6)
    )

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                map
                controlPanel
                    .padding(16)
            }
            .navigationTitle("Discover")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showResults) {
                DiscoveryResultsList(
                    roads: service.roads,
                    scoreRange: service.scoreRange,
                    onSelect: focus(on:)
                )
                .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - Map

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(service.roads) { road in
                MapPolyline(coordinates: road.clCoordinates)
                    .stroke(
                        Theme.curvatureColor(score: road.curvatureScore, in: service.scoreRange),
                        style: StrokeStyle(
                            lineWidth: road.id == selected?.id ? 8 : 4,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: - Control panel

    private var controlPanel: some View {
        VStack(spacing: 10) {
            switch service.status {
            case .failed(let message):
                banner(message, systemImage: "exclamationmark.triangle.fill", tint: .orange)
            case .loaded(let count, let fromCache) where count == 0:
                banner("No twisty roads found nearby. Try a curvier area.",
                       systemImage: "magnifyingglass", tint: .secondary)
                    .opacity(fromCache ? 0.9 : 1)
            case .loaded(let count, _):
                resultsSummary(count)
            default:
                EmptyView()
            }

            Button(action: discoverTapped) {
                HStack {
                    if isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "location.magnifyingglass")
                    }
                    Text(isWorking ? "Finding roads…" : "Discover Twisty Roads Near Me")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isWorking)
        }
    }

    private func resultsSummary(_ count: Int) -> some View {
        Button { showResults = true } label: {
            HStack {
                CurvatureLegend()
                Spacer()
                Text("\(count) road\(count == 1 ? "" : "s")")
                    .fontWeight(.semibold)
                Image(systemName: "list.bullet")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func banner(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline)
            .foregroundStyle(tint == .secondary ? .secondary : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Actions

    private func discoverTapped() {
        switch location.authorizationStatus {
        case .notDetermined:
            location.requestWhenInUse()
        case .denied, .restricted:
            service.setDenied()
        default:
            runDiscovery()
        }
    }

    private func runDiscovery() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let fix = try await location.currentLocation()
                await service.discover(around: fix.coordinate)
                fitCameraToResults()
                if !service.roads.isEmpty { showResults = true }
            } catch {
                service.setLocationError()
            }
        }
    }

    private func focus(on road: DiscoveredRoad) {
        selected = road
        showResults = false
        withAnimation {
            camera = .region(TrackGeometry.regionFitting(road.clCoordinates))
        }
    }

    private func fitCameraToResults() {
        let all = service.roads.flatMap(\.clCoordinates)
        guard !all.isEmpty else { return }
        withAnimation {
            camera = .region(TrackGeometry.regionFitting(all))
        }
    }
}

/// Small green→red legend shown once results exist.
private struct CurvatureLegend: View {
    var body: some View {
        HStack(spacing: 6) {
            Text("Gentle").font(.caption2).foregroundStyle(.secondary)
            LinearGradient(
                colors: [Theme.curvatureColor(forNormalizedScore: 0),
                         Theme.curvatureColor(forNormalizedScore: 0.5),
                         Theme.curvatureColor(forNormalizedScore: 1)],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 44, height: 6)
            .clipShape(Capsule())
            Text("Twisty").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Bottom-sheet list of ranked results.
private struct DiscoveryResultsList: View {
    let roads: [DiscoveredRoad]
    let scoreRange: ClosedRange<Double>
    let onSelect: (DiscoveredRoad) -> Void

    var body: some View {
        NavigationStack {
            List(roads) { road in
                Button { onSelect(road) } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(Theme.curvatureColor(score: road.curvatureScore, in: scoreRange))
                            .frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(road.displayName).font(.body).lineLimit(1)
                            Text("\(RydrFormat.distance(road.lengthKm * 1000)) · score \(Int(road.curvatureScore))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .navigationTitle("Twisty Roads")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#Preview {
    DiscoveryView()
}
