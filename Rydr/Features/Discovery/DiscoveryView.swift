import SwiftUI

/// Milestone 0 placeholder. Milestone 3 adds Overpass-backed algorithmic discovery and
/// curvature scoring; Milestone 4 merges in curated "Featured" routes.
struct DiscoveryView: View {
    var body: some View {
        NavigationStack {
            EmptyStateView(
                systemImage: "map",
                title: "Discover Twisty Roads",
                message: "Find the twistiest roads near you — algorithmically scored, plus a handful of curated Featured picks."
            )
            .navigationTitle("Discover")
        }
    }
}

#Preview {
    DiscoveryView()
}
