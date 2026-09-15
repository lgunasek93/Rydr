import SwiftUI

/// Reusable placeholder shown by feature screens that have no content yet.
/// Milestones 1–5 replace the bodies of the feature screens; this stays as the
/// zero-data state for each.
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        }
    }
}

#Preview {
    EmptyStateView(
        systemImage: "map",
        title: "Nothing here yet",
        message: "This screen fills in as you use Rydr."
    )
}
