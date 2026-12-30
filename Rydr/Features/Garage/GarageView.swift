import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Unified Garage Hub: Manage your vehicle fleet, browse your library of recorded drives
/// with vehicle filtering, and organize saved scenic roads with GPX import.
struct GarageView: View {
    enum SectionTab: String, CaseIterable {
        case fleet = "Fleet"
        case drives = "Drives"
        case savedRoads = "Saved Roads"
    }

    enum DriveFilter: Hashable {
        case all
        case vehicle(UUID)
        case untagged
    }

    /// Sort order for the Drives logbook. All keys read cheap stored fields (no geometry pass).
    enum DriveSort: String, CaseIterable, Identifiable {
        case newest = "Newest"
        case oldest = "Oldest"
        case distance = "Distance"
        case duration = "Duration"
        case corners = "Corners"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .newest, .oldest: return "calendar"
            case .distance: return "road.lanes"
            case .duration: return "clock"
            case .corners: return "arrow.triangle.turn.up.right.diamond"
            }
        }

        func areInIncreasingOrder(_ a: DriveRecord, _ b: DriveRecord) -> Bool {
            switch self {
            case .newest: return a.startedAt > b.startedAt
            case .oldest: return a.startedAt < b.startedAt
            case .distance: return a.distanceMeters > b.distanceMeters
            case .duration: return a.durationSec > b.durationSec
            case .corners: return (a.cornerCount ?? 0) > (b.cornerCount ?? 0)
            }
        }
    }

    /// Sort order for Saved Roads.
    enum RoadSort: String, CaseIterable, Identifiable {
        case name = "Name"
        case length = "Length"
        case twistiness = "Twistiness"
        case recent = "Recently Saved"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .name: return "textformat"
            case .length: return "road.lanes"
            case .twistiness: return "waveform.path"
            case .recent: return "clock"
            }
        }

        func areInIncreasingOrder(_ a: ScenicRoute, _ b: ScenicRoute) -> Bool {
            switch self {
            case .name:
                return (a.name ?? "").localizedCaseInsensitiveCompare(b.name ?? "") == .orderedAscending
            case .length: return a.lengthKm > b.lengthKm
            case .twistiness: return a.curvatureScore > b.curvatureScore
            case .recent: return (a.savedAt ?? .distantPast) > (b.savedAt ?? .distantPast)
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Query(sort: \Vehicle.make) private var vehicles: [Vehicle]
    @Query(sort: \DriveRecord.startedAt, order: .reverse) private var allDrives: [DriveRecord]
    @Query(sort: \ScenicRoute.name) private var savedRoads: [ScenicRoute]

    @AppStorage("activeVehicleId") private var activeVehicleIdString: String = ""

    @State private var selectedTab: SectionTab = .fleet
    @State private var driveFilter: DriveFilter = .all
    @State private var showingAddSheet = false
    @State private var vehicleToEdit: Vehicle?
    @State private var selectedRoad: ScenicRoute?
    @State private var isImportingGPX = false
    @State private var importErrorMessage: String?
    @State private var showingImportAlert = false

    // Search & sort (Drives / Saved Roads)
    @State private var driveSearch = ""
    @State private var driveSort: DriveSort = .newest
    @State private var roadSearch = ""
    @State private var roadSort: RoadSort = .name

    // MARK: - Computed Properties

    private var totalFleetDistance: Double {
        allDrives.reduce(0) { $0 + $1.distanceMeters }
    }

    private var totalFleetCorners: Int {
        allDrives.reduce(0) { $0 + ($1.cornerCount ?? 0) }
    }

    private var filteredDrives: [DriveRecord] {
        switch driveFilter {
        case .all:
            return allDrives
        case .vehicle(let id):
            return allDrives.filter { $0.vehicleId == id }
        case .untagged:
            return allDrives.filter { $0.vehicleId == nil }
        }
    }

    /// Drives after the vehicle filter, the search query, and the chosen sort — the exact list
    /// the Drives section renders and deletes from.
    private var displayedDrives: [DriveRecord] {
        let searched = driveSearch.isEmpty
            ? filteredDrives
            : filteredDrives.filter { driveMatches($0, query: driveSearch) }
        return searched.sorted(by: driveSort.areInIncreasingOrder)
    }

    /// Saved roads after the search query and the chosen sort.
    private var displayedRoads: [ScenicRoute] {
        let searched = roadSearch.isEmpty
            ? savedRoads
            : savedRoads.filter { ($0.name ?? "").localizedCaseInsensitiveContains(roadSearch) }
        return searched.sorted(by: roadSort.areInIncreasingOrder)
    }

    private func driveMatches(_ drive: DriveRecord, query: String) -> Bool {
        let q = query.lowercased()
        if let v = vehicle(for: drive.vehicleId) {
            let title = [v.nickname, v.make, v.model, v.trim]
                .compactMap { $0 }
                .joined(separator: " ")
                .lowercased()
            if title.contains(q) { return true }
        }
        let dateStr = drive.startedAt
            .formatted(.dateTime.weekday(.wide).month(.wide).day().year())
            .lowercased()
        return dateStr.contains(q)
    }

    private var displayedDistance: Double {
        displayedDrives.reduce(0) { $0 + $1.distanceMeters }
    }

    private var displayedCorners: Int {
        displayedDrives.reduce(0) { $0 + ($1.cornerCount ?? 0) }
    }

    private var untaggedCount: Int {
        allDrives.filter { $0.vehicleId == nil }.count
    }

    private var gpxContentTypes: [UTType] {
        if let gpxType = UTType(filenameExtension: "gpx") {
            return [gpxType, .xml]
        }
        return [.xml]
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Section Picker
                Picker("Section", selection: $selectedTab) {
                    ForEach(SectionTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                // Tab Content
                Group {
                    switch selectedTab {
                    case .fleet:
                        fleetSection
                    case .drives:
                        drivesSection
                    case .savedRoads:
                        savedRoadsSection
                    }
                }
            }
            .navigationTitle("Garage")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if selectedTab == .fleet {
                        Button {
                            showingAddSheet = true
                        } label: {
                            Image(systemName: "plus")
                        }
                    } else if selectedTab == .drives, !allDrives.isEmpty {
                        driveSortMenu
                    } else if selectedTab == .savedRoads {
                        if !savedRoads.isEmpty {
                            roadSortMenu
                        }
                        Button {
                            isImportingGPX = true
                        } label: {
                            Label("Import GPX", systemImage: "square.and.arrow.down")
                        }
                    }

                    if canEditCurrentSection {
                        EditButton()
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                VehicleEditSheet()
            }
            .sheet(item: $vehicleToEdit) { vehicle in
                VehicleEditSheet(vehicleToEdit: vehicle)
            }
            .sheet(item: $selectedRoad) { road in
                RoadPreviewSheet(item: .saved(road))
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .fileImporter(
                isPresented: $isImportingGPX,
                allowedContentTypes: gpxContentTypes,
                allowsMultipleSelection: false
            ) { result in
                handleGPXImport(result)
            }
            .alert("GPX Import Error", isPresented: $showingImportAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importErrorMessage ?? "Failed to import GPX file.")
            }
            .task {
                backfillLegacyGeometryStats()
            }
        }
    }

    /// Lazily computes and stores geometry stats for any legacy/imported drive that predates
    /// the `cornerCount`/`twistinessScore` fields, so their corner counts stop showing as 0.
    /// Runs once from the GarageView-level `.task`, independent of `selectedTab`, so the
    /// Fleet tab's aggregate corner totals are correct even if the user never visits the
    /// Drives tab. The render path always reads only stored values (`drive.cornerCount ?? 0`).
    private func backfillLegacyGeometryStats() {
        for drive in allDrives where !drive.hasStoredGeometryStats {
            drive.ensureGeometryStats(context: context)
        }
    }

    private var canEditCurrentSection: Bool {
        switch selectedTab {
        case .fleet:
            return !vehicles.isEmpty
        case .drives:
            return !filteredDrives.isEmpty
        case .savedRoads:
            return !savedRoads.isEmpty
        }
    }

    private var driveSortMenu: some View {
        Menu {
            Picker("Sort Drives", selection: $driveSort) {
                ForEach(DriveSort.allCases) { option in
                    Label(option.rawValue, systemImage: option.systemImage).tag(option)
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }

    private var roadSortMenu: some View {
        Menu {
            Picker("Sort Roads", selection: $roadSort) {
                ForEach(RoadSort.allCases) { option in
                    Label(option.rawValue, systemImage: option.systemImage).tag(option)
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }

    // MARK: - 1. Fleet Section

    private var fleetSection: some View {
        Group {
            if vehicles.isEmpty {
                emptyGarageView
            } else {
                List {
                    // Fleet totals summary
                    Section {
                        fleetTotalsCard
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)

                    // Vehicle cards list
                    Section {
                        ForEach(vehicles) { vehicle in
                            let vehicleDrives = allDrives.filter { $0.vehicleId == vehicle.id }
                            VehicleCard(
                                vehicle: vehicle,
                                drives: vehicleDrives,
                                isActive: vehicle.id.uuidString == activeVehicleIdString,
                                onSelectActive: {
                                    activeVehicleIdString = vehicle.id.uuidString
                                },
                                onEdit: {
                                    vehicleToEdit = vehicle
                                },
                                onViewDrives: {
                                    driveFilter = .vehicle(vehicle.id)
                                    selectedTab = .drives
                                }
                            )
                        }
                        .onDelete(perform: deleteVehicles)
                    } header: {
                        Text("Your Fleet (\(vehicles.count))")
                    } footer: {
                        Text("Tap a car to set it as active. Tap 'View Drives' to view its driving logbook.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private var fleetTotalsCard: some View {
        HStack(spacing: 12) {
            fleetStatTile(RydrFormat.distance(totalFleetDistance), label: "FLEET DISTANCE", icon: "road.lanes")
            fleetStatTile("\(allDrives.count)", label: "TOTAL DRIVES", icon: "steeringwheel")
            fleetStatTile("\(totalFleetCorners)", label: "CORNERS", icon: "arrow.triangle.turn.up.right.diamond")
        }
        .padding(.vertical, 4)
    }

    private func fleetStatTile(_ value: String, label: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.accent)

            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)

            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))
    }

    private var emptyGarageView: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "car.2.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.accent)

            VStack(spacing: 8) {
                Text("Your Garage Is Empty")
                    .font(.title2.weight(.bold))
                Text("Add the cars you drive to tag your drives and keep track of your fleet. Everything stays on this phone.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button {
                showingAddSheet = true
            } label: {
                Label("Add Your First Car", systemImage: "plus.circle.fill")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.accent)

            Spacer()
        }
        .padding()
    }

    private func deleteVehicles(at offsets: IndexSet) {
        for index in offsets {
            let vehicle = vehicles[index]
            if vehicle.id.uuidString == activeVehicleIdString {
                activeVehicleIdString = ""
            }
            context.delete(vehicle)
        }
        try? context.save()
    }

    // MARK: - 2. Drives Section

    private var drivesSection: some View {
        VStack(spacing: 0) {
            // Horizontal Vehicle Filter Pills
            if !vehicles.isEmpty || untaggedCount > 0 {
                vehicleFilterBar
                    .padding(.vertical, 6)
            }

            if filteredDrives.isEmpty {
                emptyDrivesView
            } else {
                List {
                    if displayedDrives.isEmpty {
                        // Search returned nothing (there are drives, just none matching).
                        ContentUnavailableView.search(text: driveSearch)
                            .listRowBackground(Color.clear)
                    } else {
                        // Filter/search stats header
                        Section {
                            HStack(spacing: 12) {
                                Text("\(displayedDrives.count) \(displayedDrives.count == 1 ? "drive" : "drives")")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.primary)

                                Text("·")
                                    .foregroundStyle(.secondary)

                                Text(RydrFormat.distance(displayedDistance))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                if displayedCorners > 0 {
                                    Text("·")
                                        .foregroundStyle(.secondary)
                                    Text("\(displayedCorners) corners")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))

                        // Drives list
                        Section {
                            ForEach(displayedDrives) { drive in
                                NavigationLink {
                                    DriveDetailView(drive: drive)
                                } label: {
                                    DriveRow(drive: drive, vehicle: vehicle(for: drive.vehicleId))
                                }
                            }
                            .onDelete(perform: deleteDisplayedDrives)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $driveSearch, prompt: "Search by car or date")
            }
        }
    }

    private var vehicleFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // "All" Pill
                filterPill(
                    title: "All",
                    count: allDrives.count,
                    color: Theme.accent,
                    isSelected: driveFilter == .all,
                    action: { driveFilter = .all }
                )

                // Per-Vehicle Pills
                ForEach(vehicles) { v in
                    let count = allDrives.filter { $0.vehicleId == v.id }.count
                    let title = v.displayShortTitle
                    filterPill(
                        title: title,
                        count: count,
                        color: v.displayColor,
                        isSelected: driveFilter == .vehicle(v.id),
                        action: { driveFilter = .vehicle(v.id) }
                    )
                }

                // Untagged Pill (if any)
                if untaggedCount > 0 {
                    filterPill(
                        title: "Untagged",
                        count: untaggedCount,
                        color: .secondary,
                        isSelected: driveFilter == .untagged,
                        action: { driveFilter = .untagged }
                    )
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func filterPill(
        title: String,
        count: Int,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)

                Text(title)
                    .font(.caption.weight(.semibold))

                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(isSelected ? Color.white.opacity(0.25) : Color(.systemGray4), in: Capsule())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isSelected ? Theme.accent : Color(.secondarySystemBackground),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private var emptyDrivesView: some View {
        VStack(spacing: 20) {
            Spacer()
            EmptyStateView(
                systemImage: "steeringwheel",
                title: driveFilter == .all ? "No Recorded Drives" : "No Drives for This Vehicle",
                message: driveFilter == .all
                    ? "Record your drives from the Drive screen. Your tracks, speed, corners, and stats will appear here."
                    : "Tag this vehicle on the Drive screen before starting a drive to log its history here."
            )

            if driveFilter != .all {
                Button("Show All Drives") {
                    driveFilter = .all
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
        .padding()
    }

    private func deleteDisplayedDrives(_ offsets: IndexSet) {
        for index in offsets {
            context.delete(displayedDrives[index])
        }
        try? context.save()
    }

    private func vehicle(for id: UUID?) -> Vehicle? {
        guard let id else { return nil }
        return vehicles.first { $0.id == id }
    }

    // MARK: - 3. Saved Roads Section

    private var savedRoadsSection: some View {
        Group {
            if savedRoads.isEmpty {
                VStack(spacing: 20) {
                    Spacer()
                    EmptyStateView(
                        systemImage: "map",
                        title: "No Saved Roads",
                        message: "Discover twisty roads from the Drive tab and save them, or tap the import button above to add GPX routes."
                    )
                    Button {
                        isImportingGPX = true
                    } label: {
                        Label("Import GPX Track", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    Spacer()
                }
                .padding()
            } else {
                List {
                    if displayedRoads.isEmpty {
                        ContentUnavailableView.search(text: roadSearch)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(displayedRoads) { road in
                            Button {
                                selectedRoad = road
                            } label: {
                                SavedRoadRow(road: road)
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete(perform: deleteDisplayedRoads)
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $roadSearch, prompt: "Search saved roads")
            }
        }
    }

    private func deleteDisplayedRoads(_ offsets: IndexSet) {
        for index in offsets {
            context.delete(displayedRoads[index])
        }
        try? context.save()
    }

    private func handleGPXImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let route = try GPXService.parseRoute(from: url)
                context.insert(route)
                try context.save()
                selectedRoad = route
            } catch {
                importErrorMessage = error.localizedDescription
                showingImportAlert = true
            }
        case .failure(let error):
            importErrorMessage = error.localizedDescription
            showingImportAlert = true
        }
    }
}

// MARK: - Vehicle Card

private struct VehicleCard: View {
    let vehicle: Vehicle
    let drives: [DriveRecord]
    let isActive: Bool
    let onSelectActive: () -> Void
    let onEdit: () -> Void
    let onViewDrives: () -> Void

    private var totalDistanceMeters: Double {
        drives.reduce(0) { $0 + $1.distanceMeters }
    }

    private var totalCorners: Int {
        drives.reduce(0) { $0 + ($1.cornerCount ?? 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Main row: tap to select active vehicle
            Button(action: onSelectActive) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(vehicle.displayColor.opacity(isActive ? 0.25 : 0.15))
                            .frame(width: 42, height: 42)

                        Image(systemName: isActive ? "steeringwheel" : "car.fill")
                            .font(.title3)
                            .foregroundStyle(vehicle.displayColor)

                        Circle()
                            .fill(vehicle.displayColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                            .offset(x: 13, y: 13)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(displayName)
                                .font(.headline)
                                .foregroundStyle(.primary)

                            if isActive {
                                Text("ACTIVE")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent, in: Capsule())
                            }
                        }

                        HStack(spacing: 8) {
                            if let drivetrain = vehicle.drivetrain, !drivetrain.isEmpty {
                                Label(drivetrain, systemImage: "gearshape")
                            }
                            if let trim = vehicle.trim, !trim.isEmpty {
                                Text(trim)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .buttonStyle(.plain)

            // Odometers & View Drives Bar
            HStack {
                if !drives.isEmpty {
                    HStack(spacing: 10) {
                        Label(RydrFormat.distance(totalDistanceMeters), systemImage: "road.lanes")
                        Label("\(drives.count) \(drives.count == 1 ? "drive" : "drives")", systemImage: "steeringwheel")
                        if totalCorners > 0 {
                            Label("\(totalCorners) turns", systemImage: "arrow.triangle.turn.up.right.diamond")
                        }
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.accent)
                } else {
                    Text("0 miles logged")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if !drives.isEmpty {
                    Button(action: onViewDrives) {
                        HStack(spacing: 4) {
                            Text("View Drives")
                            Image(systemName: "chevron.right")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private var displayName: String {
        var parts: [String] = []
        if let year = vehicle.year {
            parts.append(String(year))
        }
        parts.append(vehicle.make)
        parts.append(vehicle.model)

        let title = parts.joined(separator: " ")
        if let nickname = vehicle.nickname, !nickname.isEmpty {
            return "\(title) · \"\(nickname)\""
        }
        return title
    }
}

// MARK: - Drive Row

private struct DriveRow: View {
    let drive: DriveRecord
    let vehicle: Vehicle?

    private var cornersCount: Int {
        drive.cornerCount ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(drive.startedAt.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute()))
                    .font(.headline)

                Spacer()

                if let vehicle {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(vehicle.displayColor)
                            .frame(width: 6, height: 6)
                        Text(vehicle.displayTitle)
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(vehicle.displayColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(vehicle.displayColor.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 14) {
                Label(RydrFormat.distance(drive.distanceMeters), systemImage: "arrow.triangle.turn.up.right.diamond")
                Label(RydrFormat.duration(drive.durationSec), systemImage: "clock")
                Label(RydrFormat.speed(drive.avgSpeed), systemImage: "speedometer")
                if cornersCount > 0 {
                    Label("\(cornersCount)", systemImage: "steeringwheel")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Saved Road Row

private struct SavedRoadRow: View {
    let road: ScenicRoute

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(road.source == .curated ? Theme.featured : Theme.accent)
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(road.name ?? "Unnamed Road")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)

                    if road.source == .curated {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.featured)
                    }
                }

                HStack(spacing: 8) {
                    Text(RydrFormat.distance(road.lengthKm * 1000))
                    Text("·")
                    Text("Score \(Int(road.curvatureScore))")
                    if road.source == .curated {
                        Text("·")
                        Text("Curated")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    GarageView()
        .modelContainer(PersistenceController.preview.container)
}
