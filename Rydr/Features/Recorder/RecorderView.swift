import SwiftUI

/// Milestone 0 placeholder. Milestone 1 builds the CoreLocation-backed drive recorder here.
struct RecorderView: View {
    var body: some View {
        NavigationStack {
            EmptyStateView(
                systemImage: "record.circle",
                title: "Record a Drive",
                message: "Start a recording to capture your route, distance, and time. Works fully offline."
            )
            .navigationTitle("Record")
        }
    }
}

#Preview {
    RecorderView()
}
