import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// Unified flagship home screen: full live map view showing real-time user movement,
/// with the Start Drive controls front-and-center, and a scrollable drawer to discover
/// nearby twisty roads and curated featured routes.
struct MainDriveView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Vehicle.make) private var vehicles: [Vehicle]
    @AppStorage("activeVehicleId") private var activeVehicleIdString: String = ""

    @State private var location: LocationService
    @State private var recorder: DriveRecorder
    @State private var discoveryService = RoadDiscoveryService()

    private static let defaultRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 33.45, longitude: -112.07), // Phoenix
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    @State private var camera: MapCameraPosition = .userLocation(fallback: .region(defaultRegion))
    @State private var selectedVehicleId: UUID?
    @State private var savedDrive: DriveRecord?
    @State private var previewItem: RoadPreviewItem?
    @State private var showingSettings = false
    @State private var showingCockpitHUD = false
    @State private var showingRoulette = false
    @State private var showingFindRoads = false
    @State private var isDiscovering = false
    @State private var showingLocationDenied = false

    // Drawer Expansion state
    @State private var isDrawerExpanded = false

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

    init() {
        let loc = LocationService()
        _location = State(initialValue: loc)
        _recorder = State(initialValue: DriveRecorder(location: loc))
    }

    private var activeVehicle: Vehicle? {
        guard let id = selectedVehicleId else { return nil }
        return vehicles.first(where: { $0.id == id })
    }

    private var activeVehicleTitle: String {
        guard let v = activeVehicle else { return "Select Vehicle" }
        return v.displayTitle
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                // 1. Full-bleed Live Map (occupies most of the screen prior to scrolling)
                liveMapView
                    .ignoresSafeArea(edges: .all)

                // Tap-to-minimize scrim when drawer is expanded
                if isDrawerExpanded {
                    Color.black.opacity(0.18)
                        .ignoresSafeArea(edges: .all)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                isDrawerExpanded = false
                            }
                        }
                        .transition(.opacity)
                }

                // 2. Top floating controls (Settings, Cockpit HUD)
                topFloatingBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .frame(maxHeight: .infinity, alignment: .top)

                // 3. Bottom Drive & Discovery Drawer
                bottomDrawer
            }
            .navigationBarHidden(true)
            .sheet(item: $savedDrive) { drive in
                DriveSavedSummary(drive: drive)
                    .presentationDetents([.medium])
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
                    algorithmic: discoveryService.roads,
                    onSelectRoute: { item in
                        focus(on: item)
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingFindRoads) {
                FindRoadsSheet(
                    isDiscovering: isDiscovering,
                    onFindRoads: {
                        runDiscovery()
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .alert("Location Is Off", isPresented: $showingLocationDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Rydr needs your location to record drives and find roads near you. You can turn it on in Settings.")
            }
            .fullScreenCover(isPresented: $showingCockpitHUD) {
                CockpitHUDView(
                    recorder: recorder,
                    vehicleTitle: activeVehicle != nil ? activeVehicleTitle : nil,
                    onStop: {
                        showingCockpitHUD = false
                        savedDrive = recorder.stopAndSave(context: context, vehicleId: selectedVehicleId)
                    },
                    onDismiss: {
                        showingCockpitHUD = false
                    }
                )
            }
            .onAppear {
                if selectedVehicleId == nil, let activeId = UUID(uuidString: activeVehicleIdString) {
                    if vehicles.contains(where: { $0.id == activeId }) {
                        selectedVehicleId = activeId
                    }
                }
            }
        }
    }

    // MARK: - 1. Live Map View

    private var liveMapView: some View {
        Map(position: $camera) {
            // Live pulsing user location dot tracking movement
            UserAnnotation()

            // In-progress live recorded track. Isolated into its own `MapContent` type (below)
            // so appending a GPS fix invalidates only this polyline, not the whole live map
            // (discovered roads, featured routes) or the rest of MainDriveView's body.
            LiveTrackPolyline(recorder: recorder)

            // Algorithmic Discovered Roads (colored by curvature)
            ForEach(discoveryService.roads) { road in
                MapPolyline(coordinates: road.clCoordinates)
                    .stroke(
                        Theme.curvatureColor(score: road.curvatureScore, in: discoveryService.scoreRange),
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                    )
            }

            // Curated Featured Routes (distinct orange styling with start pin)
            ForEach(featured) { route in
                MapPolyline(coordinates: route.clCoordinates)
                    .stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: route.clCoordinates)
                    .stroke(Theme.featured, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))

                if let start = route.startCoordinate {
                    Annotation(route.name, coordinate: start) {
                        Button {
                            focus(on: .featured(route))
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
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
    }

    // MARK: - 2. Top Floating Controls

    private var topFloatingBar: some View {
        HStack {
            // Rydr Brand Pill
            HStack(spacing: 6) {
                Image(systemName: "steeringwheel")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text("RYDR")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .tracking(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .floatingGlass(in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 4)

            Spacer()

            // Cockpit HUD (Visible when recording)
            if recorder.isRecording {
                Button {
                    showingCockpitHUD = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                        Text("HUD")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.recording, in: Capsule())
                    .shadow(color: Theme.recording.opacity(0.4), radius: 4)
                }
                .buttonStyle(.plain)
            }

            // Settings Button
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(9)
                    .floatingGlass(in: Circle(), interactive: true)
                    .shadow(color: .black.opacity(0.12), radius: 4)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3. Bottom Drive & Discovery Drawer

    private var bottomDrawer: some View {
        VStack(spacing: 0) {
            // Persistent Drawer Header (grabber + prominent minimize button when expanded)
            drawerHeader

            if isDrawerExpanded {
                // Expanded scrollable drawer container
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Quick Drive Controls
                        driveControlSection

                        // Expanded Section: Discovery Tools & Featured Routes
                        discoveryDrawerContent

                        // Bottom Back to Map dismiss button
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                isDrawerExpanded = false
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.down")
                                Text("Back to Map")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(Color(.secondarySystemBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                // Collapsed resting dock: Drive Controls + Expand Teaser
                VStack(spacing: 8) {
                    driveControlSection

                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            isDrawerExpanded = true
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.accent)
                            Text("Explore Twisty Roads & Featured Routes")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.up")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .frame(height: isDrawerExpanded ? 530 : 145)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.18), radius: 12, y: -4)
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isDrawerExpanded)
    }

    // MARK: - Drawer Header

    private var drawerHeader: some View {
        VStack(spacing: 6) {
            // Grabber Handle
            Capsule()
                .fill(Color.secondary.opacity(0.35))
                .frame(width: 38, height: 5)
                .padding(.top, 10)

            if isDrawerExpanded {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                        Text("EXPLORE & ROUTES")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .tracking(1.2)
                    }

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            isDrawerExpanded = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.down.circle.fill")
                                .font(.system(size: 17))
                            Text("Minimize")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(.secondarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 15)
                .onEnded { value in
                    if value.translation.height > 25 {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            isDrawerExpanded = false
                        }
                    } else if value.translation.height < -25 {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            isDrawerExpanded = true
                        }
                    }
                }
        )
        .onTapGesture {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                isDrawerExpanded.toggle()
            }
        }
    }

    // MARK: - Drive Control Section

    private var driveControlSection: some View {
        VStack(spacing: 8) {
            if !recorder.isRecording {
                vehiclePickerMenu

                Button {
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    startDrive()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text("START DRIVE")
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .tracking(1.4)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        Theme.primaryActionGradient,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                    )
                    .shadow(color: Theme.accent.opacity(0.32), radius: 6, y: 2)
                }
                .buttonStyle(TactilePillButtonStyle())
            } else {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(Theme.recording).frame(width: 8, height: 8)
                        Text("TRACKING DRIVE")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundStyle(.secondary)

                        if activeVehicle != nil {
                            Text("·")
                                .foregroundStyle(.secondary)
                            Text(activeVehicleTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 8) {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let elapsed = recorder.startedAt.map { Date().timeIntervalSince($0) } ?? 0
                            compactStat(RydrFormat.duration(elapsed), label: "TIME")
                        }
                        compactStat(RydrFormat.distance(recorder.distanceMeters), label: "DISTANCE")
                        compactStat(RydrFormat.speed(recorder.currentSpeed), label: "SPEED")
                    }

                    Button {
                        let notification = UINotificationFeedbackGenerator()
                        notification.notificationOccurred(.success)
                        savedDrive = recorder.stopAndSave(context: context, vehicleId: selectedVehicleId)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "stop.fill")
                                .font(.subheadline.weight(.bold))
                            Text("FINISH DRIVE")
                                .font(.system(size: 14, weight: .black, design: .monospaced))
                                .tracking(1.4)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            Color(red: 0.22, green: 0.22, blue: 0.24),
                            in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }
            }
        }
    }

    private var vehiclePickerMenu: some View {
        Menu {
            Button("No Vehicle") { selectedVehicleId = nil }
            Divider()
            ForEach(vehicles) { vehicle in
                Button {
                    selectedVehicleId = vehicle.id
                } label: {
                    HStack {
                        Text(vehicle.displayTitle)
                        if selectedVehicleId == vehicle.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "car.side.fill")
                    .font(.caption)
                    .foregroundStyle(activeVehicle?.displayColor ?? Theme.accent)
                Text(activeVehicleTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func compactStat(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.small))
    }

    // MARK: - Discovery Content Inside Expanded Drawer

    private var discoveryDrawerContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Divider()

            // Discovery Buttons Row: Find Roads + Surprise Me
            HStack(spacing: 10) {
                Button {
                    showingFindRoads = true
                } label: {
                    HStack(spacing: 8) {
                        if isDiscovering {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "location.magnifyingglass")
                        }
                        Text(isDiscovering ? "Scanning Roads…" : "Find Roads")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .tint(Theme.accent)
                .disabled(isDiscovering)

                Button {
                    showingRoulette = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "dice.fill")
                        Text("Surprise Me")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .tint(Theme.featured)
            }

            // Curvature Legend
            CurvatureLegendBar()

            // Featured Scenic Routes Carousel
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("FEATURED SCENIC ROUTES", systemImage: "star.fill")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(Theme.featured)
                    Spacer()
                    if activeDistanceFilter != .any {
                        Text("\(filteredFeatured.count) of \(featured.count) (\(activeDistanceFilter.rawValue))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(featured.count) routes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if !filteredFeatured.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(filteredFeatured) { route in
                                FeaturedRouteMiniCard(route: route) {
                                    focus(on: .featured(route))
                                }
                            }
                        }
                    }
                } else {
                    HStack {
                        Text("No featured routes in this distance range (\(activeDistanceFilter.rawValue)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Show All") {
                            distanceFilterRaw = RoadDistanceFilter.any.rawValue
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.vertical, 8)
                }
            }

            // Discovered Nearby Roads List (if loaded)
            if !discoveryService.roads.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("TWISTY ROADS NEAR YOU", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(discoveryService.roads.count) found")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(discoveryService.roads.prefix(5)) { road in
                        Button {
                            focus(on: .discovered(road))
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(Theme.curvatureColor(score: road.curvatureScore, in: discoveryService.scoreRange))
                                    .frame(width: 10, height: 10)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(road.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(RydrFormat.distance(road.lengthKm * 1000)) · Score \(Int(road.curvatureScore))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    /// Asks for location the first time (iOS shows its prompt only once) and reports whether we may use it.
    private func ensureLocationAccess() async -> Bool {
        switch await location.requestAuthorization() {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        case .denied, .restricted:
            showingLocationDenied = true
            return false
        default:
            return false
        }
    }

    private func startDrive() {
        Task {
            guard await ensureLocationAccess() else { return }
            recorder.start()
        }
    }

    private func runDiscovery() {
        isDiscovering = true
        Task {
            defer { isDiscovering = false }
            guard await ensureLocationAccess() else { return }
            do {
                let fix = try await location.currentLocation()
                await discoveryService.discover(around: fix.coordinate)
                if let firstRoad = discoveryService.roads.first {
                    withAnimation {
                        camera = .region(TrackGeometry.regionFitting(firstRoad.clCoordinates))
                    }
                }
            } catch {
                discoveryService.setLocationError()
            }
        }
    }

    private func focus(on item: RoadPreviewItem) {
        withAnimation {
            camera = .region(TrackGeometry.regionFitting(item.clCoordinates))
        }
        previewItem = item
    }
}

// MARK: - Live Track Polyline

/// Renders the in-progress recorded track as its own `MapContent` node. `recorder.points`
/// grows on every accepted GPS fix; because this type has its own `body`, SwiftUI's
/// observation tracking scopes that invalidation to just this polyline re-drawing, instead of
/// re-evaluating all of `MainDriveView.body` (drawer, featured carousel, discovered-road
/// list, other polylines) on every single fix.
private struct LiveTrackPolyline: MapContent {
    let recorder: DriveRecorder

    var body: some MapContent {
        if recorder.isRecording, recorder.points.count >= 2 {
            MapPolyline(coordinates: recorder.points.map(\.clLocationCoordinate))
                .stroke(Theme.recording, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Mini Featured Route Card

private struct FeaturedRouteMiniCard: View {
    let route: FeaturedRoute
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.featured)
                    Text(route.region)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Text(route.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(RydrFormat.distance(route.lengthKm * 1000))
                    Text("·")
                    Text("Score \(Int(route.curvatureScore))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(width: 200, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Curvature Legend Bar

private struct CurvatureLegendBar: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Gentle")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            LinearGradient(
                colors: [
                    Theme.curvatureColor(forNormalizedScore: 0),
                    Theme.curvatureColor(forNormalizedScore: 0.5),
                    Theme.curvatureColor(forNormalizedScore: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 6)
            .clipShape(Capsule())

            Text("Twisty")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Tactile Pill Button Style

private struct TactilePillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
