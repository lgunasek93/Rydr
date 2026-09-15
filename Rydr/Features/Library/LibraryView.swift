import SwiftUI
import SwiftData

/// Milestone 2: lists saved drives with map replay + delete. Saved roads and GPX arrive
/// in Milestone 5.
struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \DriveRecord.startedAt, order: .reverse) private var drives: [DriveRecord]

    var body: some View {
        NavigationStack {
            Group {
                if drives.isEmpty {
                    EmptyStateView(
                        systemImage: "books.vertical",
                        title: "No Drives Yet",
                        message: "Record a drive and it'll show up here, ready to replay on the map."
                    )
                } else {
                    List {
                        ForEach(drives) { drive in
                            NavigationLink {
                                DriveDetailView(drive: drive)
                            } label: {
                                DriveRow(drive: drive)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                if !drives.isEmpty {
                    EditButton()
                }
            }
        }
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets {
            context.delete(drives[index])
        }
        try? context.save()
    }
}

/// One row in the Library drive list.
private struct DriveRow: View {
    let drive: DriveRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(drive.startedAt.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute()))
                .font(.headline)
            HStack(spacing: 16) {
                Label(RydrFormat.distance(drive.distanceMeters), systemImage: "arrow.triangle.turn.up.right.diamond")
                Label(RydrFormat.duration(drive.durationSec), systemImage: "clock")
                Label(RydrFormat.speed(drive.avgSpeed), systemImage: "speedometer")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    LibraryView()
        .modelContainer(PersistenceController.preview.container)
}
