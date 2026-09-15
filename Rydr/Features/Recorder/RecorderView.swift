import SwiftUI
import SwiftData
import CoreLocation
import UIKit

/// Drive recording screen (Milestone 1). Handles permission states, start/stop, live
/// stats, and a save confirmation. Framing is recreational, not competitive (plan §10).
struct RecorderView: View {
    @Environment(\.modelContext) private var context

    @State private var location: LocationService
    @State private var recorder: DriveRecorder
    @State private var savedDrive: DriveRecord?

    init() {
        let service = LocationService()
        _location = State(initialValue: service)
        _recorder = State(initialValue: DriveRecorder(location: service))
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
            .sheet(item: $savedDrive) { drive in
                DriveSavedSummary(drive: drive)
                    .presentationDetents([.medium])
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
        VStack(spacing: 32) {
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
            Spacer()
            Button { recorder.start() } label: {
                Label("Start Drive", systemImage: "record.circle.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.red)
        }
        .rydrScreenPadding()
        .padding(.bottom, 24)
    }

    // MARK: - Recording

    private var recordingView: some View {
        VStack(spacing: 28) {
            HStack(spacing: 8) {
                Circle().fill(.red).frame(width: 10, height: 10)
                Text("Recording")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 12)

            // Elapsed time ticks once per second without a model-side timer.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let elapsed = recorder.startedAt.map { Date().timeIntervalSince($0) } ?? 0
                statHero(value: RydrFormat.duration(elapsed), label: "Elapsed")
            }

            HStack(spacing: 12) {
                statTile(value: RydrFormat.distance(recorder.distanceMeters), label: "Distance")
                statTile(value: RydrFormat.speed(recorder.currentSpeed), label: "Speed")
            }

            Text("Keep your eyes on the road — lock your phone and drive.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Button {
                savedDrive = recorder.stopAndSave(context: context)
            } label: {
                Label("Stop & Save", systemImage: "stop.circle.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.red)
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

/// Brief confirmation shown after a drive is saved. Full map replay is Milestone 2.
private struct DriveSavedSummary: View {
    let drive: DriveRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(.green)
            Text("Drive Saved")
                .font(.title2.weight(.bold))

            HStack(spacing: 12) {
                summaryTile(RydrFormat.distance(drive.distanceMeters), "Distance")
                summaryTile(RydrFormat.duration(drive.durationSec), "Time")
                summaryTile(RydrFormat.speed(drive.avgSpeed), "Avg")
            }

            Text("Find it in your Library.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(28)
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
