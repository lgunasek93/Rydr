import SwiftUI
import SwiftData

/// Root tab navigation: Record / Discover / Library / Garage (plan §9, Milestone 0).
struct RootView: View {
    enum Tab: Hashable {
        case record, discover, library, garage
    }

    @State private var selection: Tab = .discover

    var body: some View {
        TabView(selection: $selection) {
            RecorderView()
                .tabItem { Label("Record", systemImage: "record.circle") }
                .tag(Tab.record)

            DiscoveryView()
                .tabItem { Label("Discover", systemImage: "map") }
                .tag(Tab.discover)

            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(Tab.library)

            GarageView()
                .tabItem { Label("Garage", systemImage: "car.2") }
                .tag(Tab.garage)
        }
        .tint(Theme.accent)
    }
}

#Preview {
    RootView()
        .modelContainer(PersistenceController.preview.container)
}
