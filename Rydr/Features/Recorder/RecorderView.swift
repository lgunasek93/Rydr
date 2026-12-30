import SwiftUI
import SwiftData
import CoreLocation
import UIKit

/// Drive recording screen (Milestones 1 & 5). Handles permission states, start/stop, live
/// stats, vehicle tagging, and save confirmation. Framing is recreational, not competitive (plan §10).
struct RecorderView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Vehicle.make) private var vehicles: [Vehicle]
    @AppStorage("activeVehicleId") private var activeVehicleIdString: String = ""

    let location: LocationService
    let recorder: DriveRecorder
    @State private var savedDrive: DriveRecord?
    @State private var selectedVehicleId: UUID?
    @State private var showingCockpitHUD = false
    @State private var isPulsing = false

    init(location: LocationService? = nil, recorder: DriveRecorder? = nil) {
        let service = location ?? LocationService()
        self.location = service
        self.recorder = recorder ?? DriveRecorder(location: service)
    }

    private var activeVehicleTitle: String? {
        guard let id = selectedVehicleId, let v = vehicles.first(where: { $0.id == id }) else { return nil }
        return v.displayTitle
    }

    var body: some View {
        NavigationStack {
            Group {
                switch location.authorizationStatus {
                case .notDetermined:
                    permissionPrompt
                case .denied, .restricted:
                    permissionDenied
                default:
                    recorder.isRecording ? AnyView(recordingView) : AnyView(idleView)
                }
            }
            .navigationTitle("Record")
            .toolbar {
                if recorder.isRecording {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingCockpitHUD = true
                        } label: {
                            Label("Cockpit HUD", systemImage: "gauge.with.dots.needle.bottom.50percent")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
            }
            .sheet(item: $savedDrive) { drive in
                DriveSavedSummary(drive: drive)
                    .presentationDetents([.medium])
            }
            .fullScreenCover(isPresented: $showingCockpitHUD) {
                CockpitHUDView(
                    recorder: recorder,
                    vehicleTitle: activeVehicleTitle,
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

    // MARK: - Permission states

    private var permissionPrompt: some View {
        VStack(spacing: 20) {
            EmptyStateView(
                systemImage: "location.circle",
                title: "Location Needed",
                message: "Rydr records your route, distance, and time using your location. It works with the screen off and your phone in your pocket."
            )
            Button("Enable Location") { location.requestWhenInUse() }
                .buttonStyle(.borderedProminent)
        }
        .rydrScreenPadding()
    }

    private var permissionDenied: some View {
        VStack(spacing: 20) {
            EmptyStateView(
                systemImage: "location.slash",
                title: "Location Is Off",
                message: "Rydr can't record a drive without location access. Turn it on in Settings to get started."
            )
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .rydrScreenPadding()
    }

    // MARK: - Idle

    private var idleView: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: "steeringwheel")
                .font(.system(size: 64))
                .foregroundStyle(Theme.accent)
            Text("Ready to drive")
                .font(.title2.weight(.semibold))
            Text("Start a recording, then lock your phone. Rydr keeps tracking in the background.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !vehicles.isEmpty {
                vehiclePickerMenu
            }

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                recorder.start()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "record.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("START DRIVE")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .tracking(1.4)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.94, green: 0.16, blue: 0.20),
                            Color(red: 0.76, green: 0.08, blue: 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .shadow(color: Color.red.opacity(0.32), radius: 8, y: 3)
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.bottom, 8)
        }
        .rydrScreenPadding()
        .padding(.bottom, 24)
    }

    private var vehiclePickerMenu: some View {
        Menu {
            Button("No Vehicle") {
                selectedVehicleId = nil
            }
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
            HStack(spacing: 8) {
                Image(systemName: "car.side.fill")
                Text(currentVehicleLabel)
                    .fontWeight(.medium)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var currentVehicleLabel: String {
        if let id = selectedVehicleId, let v = vehicles.first(where: { $0.id == id }) {
            return v.displayTitle
        }
        return "Select Vehicle"
    }

    // MARK: - Recording

    private var gpsStatusText: String {
        if recorder.points.isEmpty {
            return "Acquiring Fix"
        }
        if let acc = recorder.lastFixAccuracy {
            if acc <= 15 { return "GPS Strong" }
            if acc <= 35 { return "GPS Active" }
            return "GPS Weak (±\(Int(acc))m)"
        }
        return "GPS Active"
    }

    private var gpsStatusColor: Color {
        if recorder.points.isEmpty { return .orange }
        if let acc = recorder.lastFixAccuracy, acc > 35 { return .orange }
        return .green
    }

    private var gpsIcon: String {
        if recorder.points.isEmpty { return "antenna.radiowaves.left.and.right" }
        return "location.fill"
    }

    private var recordingView: some View {
        VStack(spacing: 28) {
            HStack(spacing: 8) {
                Circle()
                    .fill(.red)
                    .frame(width: 10, height: 10)
                    .scaleEffect(isPulsing ? 1.25 : 0.85)
                    .opacity(isPulsing ? 1.0 : 0.5)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: isPulsing)

                Text("Recording")
                    .font(.subheadline.weight(.semibold))

                if let id = selectedVehicleId, let v = vehicles.first(where: { $0.id == id }) {
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(v.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: gpsIcon)
                        .font(.caption2)
                    Text(gpsStatusText)
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(gpsStatusColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(.secondarySystemBackground), in: Capsule())
            }
            .padding(.top, 12)
            .onAppear {
                isPulsing = true
            }

            // Elapsed time ticks once per second without a model-side timer.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let elapsed = recorder.startedAt.map { Date().timeIntervalSince($0) } ?? 0
                statHero(value: RydrFormat.duration(elapsed), label: "Elapsed")
            }

            HStack(spacing: 12) {
                statTile(value: RydrFormat.distance(recorder.distanceMeters), label: "Distance")
                statTile(value: RydrFormat.speed(recorder.currentSpeed), label: "Speed")
            }

            VStack(spacing: 4) {
                Text("Keep your eyes on the road — lock your phone and drive.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if recorder.points.count > 0 {
                    Text("\(recorder.points.count) waypoints captured")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            Button {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                savedDrive = recorder.stopAndSave(context: context, vehicleId: selectedVehicleId)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "stop.fill")
                        .font(.subheadline.weight(.bold))
                    Text("FINISH DRIVE")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .tracking(1.4)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    Color(red: 0.22, green: 0.22, blue: 0.24),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.bottom, 8)
        }
        .rydrScreenPadding()
        .padding(.bottom, 24)
    }

    private func statHero(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Brief confirmation shown after a drive is saved (Milestones 1 & 5).
struct DriveSavedSummary: View {
    let drive: DriveRecord
    @Environment(\.dismiss) private var dismiss
    @Query private var vehicles: [Vehicle]

    @State private var showingPostcard = false

    // The drive was just saved with geometry stats already populated by `DriveRecorder`, so
    // this reads them once instead of recomputing via a computed property on every redraw.
    @State private var telemetry = DriveTelemetrySummary(
        totalCorners: 0,
        sweepingCurves: 0,
        hairpins: 0,
        twistinessScore: 0,
        badges: []
    )

    private var taggedVehicle: Vehicle? {
        guard let vid = drive.vehicleId else { return nil }
        return vehicles.first { $0.id == vid }
    }

    private var taggedVehicleTitle: String? {
        taggedVehicle?.displayTitle
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)

            Text("Drive Saved")
                .font(.title2.weight(.bold))

            if let vehicle = taggedVehicleTitle {
                Label(vehicle, systemImage: "steeringwheel")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                summaryTile(RydrFormat.distance(drive.distanceMeters), "Distance")
                summaryTile(RydrFormat.duration(drive.durationSec), "Time")
                summaryTile("\(telemetry.totalCorners)", "Corners")
            }

            // Badges earned
            if !telemetry.badges.isEmpty {
                HStack(spacing: 8) {
                    ForEach(telemetry.badges) { badge in
                        HStack(spacing: 4) {
                            Image(systemName: badge.icon)
                            Text(badge.title)
                        }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    showingPostcard = true
                } label: {
                    Label("Share Postcard", systemImage: "photo.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .sheet(isPresented: $showingPostcard) {
            DrivePostcardExportSheet(drive: drive, vehicle: taggedVehicle, telemetry: telemetry)
        }
        .task {
            telemetry = drive.telemetrySummary()
        }
    }

    private func summaryTile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

#Preview {
    RecorderView()
        .modelContainer(PersistenceController.preview.container)
}
