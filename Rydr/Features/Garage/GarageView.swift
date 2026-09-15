import SwiftUI

/// Milestone 0 placeholder. Milestone 5 adds local vehicle CRUD.
struct GarageView: View {
    var body: some View {
        NavigationStack {
            EmptyStateView(
                systemImage: "car.2",
                title: "Your Garage",
                message: "Add the cars you drive. Everything stays on this device."
            )
            .navigationTitle("Garage")
        }
    }
}

#Preview {
    GarageView()
}
