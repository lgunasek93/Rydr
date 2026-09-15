import SwiftUI

/// Milestone 0 placeholder. Milestone 2 lists saved drives with map replay; Milestone 5
/// adds saved roads and GPX export/import.
struct LibraryView: View {
    var body: some View {
        NavigationStack {
            EmptyStateView(
                systemImage: "books.vertical",
                title: "Your Library",
                message: "Saved drives and roads live here. Record a drive or save a road to get started."
            )
            .navigationTitle("Library")
        }
    }
}

#Preview {
    LibraryView()
}
