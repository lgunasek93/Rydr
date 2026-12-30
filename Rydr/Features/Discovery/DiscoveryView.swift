import SwiftUI
import MapKit
import CoreLocation

/// Algorithmic + curated road discovery (Milestones 3–4). Finds twisty roads near you,
/// ranks them by curvature, and renders them on the map colored by score — with curated
/// "Featured" picks always shown in a distinct style. Tap-to-navigate arrives at M5.
struct DiscoveryView: View {
    @State private var location = LocationService()
    @State private var service = RoadDiscoveryService()
    @State private var camera: MapCameraPosition = .region(Self.defaultRegion)
    @State private var isWorking = false
    @State private var showResults = false
    @State private var didInitialFit = false
    @State private var previewItem: RoadPreviewItem?
    @State private var showingSettings = false
    @State private var showingRoulette = false
    @State private var showingFindRoads = false
    @State private var visibleCenter: CLLocationCoordinate2D?
    @State private var lastSearchedCenter: CLLocationCoordinate2D?
    @State private var showSearchThisArea = false
    @State private var searchTask: Task<Void, Never>?

    @AppStorage("tuning_distanceFilter") private var distanceFilterRaw: String = DiscoveryTuning.defaultDistanceFilterRaw
    @AppStorage("tuning_customDistanceMiles") private var customDistanceMiles: Double = DiscoveryTuning.defaultCustomDistanceMiles

    private let featured = FeaturedRoutesStore.shared.routes

    private var activeDistanceFilter: RoadDistanceFilter {
        RoadDistanceFilter(rawValue: distanceFilterRaw) ?? .any
    }

    private var filteredFeatured: [FeaturedRoute] {
        guard activeDistanceFilter != .any else { return featured }
        return featured.filter {
            activeDistanceFilter.matches(lengthKm: $0.lengthKm, customTargetMiles: customDistanceMiles)
        }
    }

    private static let defaultRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 33.45, longitude: -112.07), // Phoenix
        span: MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
    )

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                map
                controlPanel.padding(16)
            }
            .overlay(alignment: .top) {
                searchThisAreaButton
                    .padding(.top, 8)
            }
            .navigationTitle("Discover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .task {
                // On first appearance, frame the whole curated set so the map feels full
                // before the user searches (plan §13: "launch where your curated roads are").
                guard !didInitialFit, !featured.isEmpty else { return }
                didInitialFit = true
                let all = featured.flatMap(\.clCoordinates)
                camera = .region(TrackGeometry.regionFitting(all))
            }
            .sheet(isPresented: $showResults) {
                DiscoveryResultsList(
                    featured: filteredFeatured,
                    algorithmic: service.roads,
                    scoreRange: service.scoreRange,
                    onSelectFeatured: focus(onFeatured:),
                    onSelectAlgorithmic: focus(onAlgorithmic:)
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $previewItem) { item in
                RoadPreviewSheet(item: item)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheet()
            }
            .sheet(isPresented: $showingRoulette) {
                RoadRouletteSheet(
                    featured: featured,
                    algorithmic: service.roads,
                    onSelectRoute: { item in
                        switch item {
                        case .featured(let r): focus(onFeatured: r)
                        case .discovered(let r): focus(onAlgorithmic: r)
                        case .saved: break
                        }
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingFindRoads) {
                FindRoadsSheet(
                    isDiscovering: isWorking,
                    onFindRoads: {
                        discoverTapped()
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Map

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()

            // Algorithmic results: colored by curvature score.
            ForEach(service.roads) { road in
                MapPolyline(coordinates: road.clCoordinates)
                    .stroke(
                        Theme.curvatureColor(score: road.curvatureScore, in: service.scoreRange),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    )
            }

            // Featured routes: always visible, distinct orange line with a white casing
            // and a star at the start so they read differently from algorithmic results.
            ForEach(featured) { route in
                MapPolyline(coordinates: route.clCoordinates)
                    .stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: route.clCoordinates)
                    .stroke(Theme.featured, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                if let start = route.startCoordinate {
                    Annotation(route.name, coordinate: start) {
                        Button {
                            focus(onFeatured: route)
                        } label: {
                            Image(systemName: "star.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.featured)
                                .background(Circle().fill(.white).padding(2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            handleCameraChange(context.region.center)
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
            case .loaded(let count, _) where count == 0:
                banner("No twisty roads found nearby — but Featured picks are on the map.",
                       systemImage: "star.circle", tint: .secondary)
            case .loaded:
                resultsSummary
            case .idle where !featured.isEmpty:
                resultsSummary
            case .idle, .loading:
                EmptyView()
            }

            HStack(spacing: 10) {
                Button {
                    showingFindRoads = true
                } label: {
                    HStack {
                        if isWorking {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "location.magnifyingglass")
                        }
                        Text(isWorking ? "Finding roads…" : "Find Roads")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isWorking)

                Button {
                    showingRoulette = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "dice.fill")
                        Text("Surprise Me")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Theme.featured)
            }
        }
    }

    private var resultsSummary: some View {
        Button { showResults = true } label: {
            HStack {
                CurvatureLegend()
                Spacer()
                Text(summaryText)
                    .fontWeight(.semibold)
                Image(systemName: "list.bullet")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var summaryText: String {
        let algo = service.roads.count
        let feat = filteredFeatured.count
        if algo > 0 { return "\(algo) nearby · \(feat) featured" }
        return "\(feat) featured"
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

    @ViewBuilder
    private var searchThisAreaButton: some View {
        if showSearchThisArea, let visibleCenter {
            Button {
                searchThisAreaTapped(center: visibleCenter)
            } label: {
                HStack(spacing: 7) {
                    if isWorking {
                        ProgressView()
                            .tint(.primary)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.bold))
                    }
                    Text(isWorking ? "Searching Area…" : "Search This Area")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.14), radius: 8, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Actions

    private func handleCameraChange(_ center: CLLocationCoordinate2D) {
        visibleCenter = center

        guard let last = lastSearchedCenter else {
            let defaultLoc = CLLocation(latitude: Self.defaultRegion.center.latitude, longitude: Self.defaultRegion.center.longitude)
            let currLoc = CLLocation(latitude: center.latitude, longitude: center.longitude)
            let dist = defaultLoc.distance(from: currLoc)
            let threshold = min(DiscoveryTuning.searchRadiusMeters * 0.35, 7_000)
            if dist > threshold && !showSearchThisArea {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    showSearchThisArea = true
                }
            }
            return
        }

        let from = CLLocation(latitude: last.latitude, longitude: last.longitude)
        let to = CLLocation(latitude: center.latitude, longitude: center.longitude)
        let distance = from.distance(from: to)

        let threshold = min(DiscoveryTuning.searchRadiusMeters * 0.35, 7_000)

        if distance > threshold && !showSearchThisArea {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                showSearchThisArea = true
            }
        } else if distance <= threshold && showSearchThisArea {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                showSearchThisArea = false
            }
        }
    }

    private func searchThisAreaTapped(center: CLLocationCoordinate2D) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            showSearchThisArea = false
        }
        lastSearchedCenter = center
        searchTask?.cancel()
        isWorking = true
        searchTask = Task {
            defer { isWorking = false }
            await service.discover(around: center)
            if !Task.isCancelled && !service.roads.isEmpty {
                showResults = true
            }
        }
    }

    private func discoverTapped() {
        switch location.authorizationStatus {
        case .notDetermined:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                showSearchThisArea = false
            }
            searchTask?.cancel()
            isWorking = true
            searchTask = Task {
                defer { isWorking = false }
                let status = await location.requestAuthorization()
                guard !Task.isCancelled else { return }
                switch status {
                case .authorizedWhenInUse, .authorizedAlways:
                    await performDiscovery()
                case .denied, .restricted:
                    service.setDenied()
                default:
                    break
                }
            }
        case .denied, .restricted:
            service.setDenied()
        default:
            runDiscovery()
        }
    }

    private func runDiscovery() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            showSearchThisArea = false
        }
        searchTask?.cancel()
        isWorking = true
        searchTask = Task {
            defer { isWorking = false }
            await performDiscovery()
        }
    }

    /// Core "find near me" flow shared by the first-run (permission prompt) and normal paths.
    private func performDiscovery() async {
        do {
            let fix = try await location.currentLocation()
            lastSearchedCenter = fix.coordinate
            await service.discover(around: fix.coordinate)
            if !Task.isCancelled {
                fitCameraToResults()
                if !service.roads.isEmpty { showResults = true }
            }
        } catch {
            if !Task.isCancelled {
                service.setLocationError()
            }
        }
    }

    private func focus(onFeatured route: FeaturedRoute) {
        showResults = false
        withAnimation { camera = .region(TrackGeometry.regionFitting(route.clCoordinates)) }
        previewItem = .featured(route)
    }

    private func focus(onAlgorithmic road: DiscoveredRoad) {
        showResults = false
        withAnimation { camera = .region(TrackGeometry.regionFitting(road.clCoordinates)) }
        previewItem = .discovered(road)
    }

    private func fitCameraToResults() {
        let all = service.roads.flatMap(\.clCoordinates)
        guard !all.isEmpty else { return }
        withAnimation { camera = .region(TrackGeometry.regionFitting(all)) }
    }
}

/// Small green→red legend shown alongside the results summary.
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
            .frame(width: 40, height: 6)
            .clipShape(Capsule())
            Text("Twisty").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Bottom-sheet list of results, filterable between all / featured / algorithmic. Curated
/// routes are ranked at or above algorithmic ones of similar score (plan §6 step 5).
private struct DiscoveryResultsList: View {
    let featured: [FeaturedRoute]
    let algorithmic: [DiscoveredRoad]
    let scoreRange: ClosedRange<Double>
    let onSelectFeatured: (FeaturedRoute) -> Void
    let onSelectAlgorithmic: (DiscoveredRoad) -> Void

    enum Filter: String, CaseIterable { case all = "All", featured = "Featured", twisty = "Twisty" }
    @State private var filter: Filter = .all

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding()

                List {
                    if filter != .twisty {
                        Section("Featured") {
                            ForEach(featured) { route in
                                Button { onSelectFeatured(route) } label: { featuredRow(route) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    if filter != .featured, !algorithmic.isEmpty {
                        Section("Twisty Roads Nearby") {
                            ForEach(algorithmic) { road in
                                Button { onSelectAlgorithmic(road) } label: { algorithmicRow(road) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Roads")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func featuredRow(_ route: FeaturedRoute) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "star.circle.fill")
                .foregroundStyle(Theme.featured)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(route.name).font(.body.weight(.medium)).lineLimit(1)
                Text("\(route.region) · \(RydrFormat.distance(route.lengthKm * 1000))")
                    .font(.caption).foregroundStyle(.secondary)
                Text(route.blurb).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func algorithmicRow(_ road: DiscoveredRoad) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.curvatureColor(score: road.curvatureScore, in: scoreRange))
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(road.displayName).font(.body).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(RydrFormat.distance(road.lengthKm * 1000)) · score \(Int(road.curvatureScore))")
                    Text("·")
                    Label(road.speedBadgeText, systemImage: "speedometer")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
    }
}

#Preview {
    DiscoveryView()
}
