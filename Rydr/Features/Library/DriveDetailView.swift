import SwiftUI
import SwiftData

/// Replays a saved drive: the track on a map with a stats summary (Milestone 2).
struct DriveDetailView: View {
    let drive: DriveRecord

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TrackMapView(coordinates: drive.coordinates)
                .ignoresSafeArea(edges: .bottom)

            statsCard
                .padding(16)
        }
        .navigationTitle(drive.startedAt.formatted(.dateTime.month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .confirmationDialog("Delete this drive?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Drive", role: .destructive, action: deleteDrive)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private var statsCard: some View {
        VStack(spacing: 12) {
            Text(drive.startedAt.formatted(.dateTime.weekday(.wide).month().day().hour().minute()))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                stat(RydrFormat.distance(drive.distanceMeters), "Distance")
                stat(RydrFormat.duration(drive.durationSec), "Time")
                stat(RydrFormat.speed(drive.avgSpeed), "Avg Speed")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func deleteDrive() {
        context.delete(drive)
        try? context.save()
        dismiss()
    }
}
