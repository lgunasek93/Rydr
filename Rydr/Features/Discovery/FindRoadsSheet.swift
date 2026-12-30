import SwiftUI

/// Sheet presenting road discovery tuning options to the user before finding roads.
/// Lets drivers customize radius, curvature, speed, and road classes, then trigger discovery.
struct FindRoadsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let isDiscovering: Bool
    let onFindRoads: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DiscoveryTuningView()
                } header: {
                    Text("Tuning Options")
                } footer: {
                    Text("Adjust your search radius, minimum curvature, and speed limits to find the right twisty roads for your drive.")
                }
            }
            .navigationTitle("Find Roads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: isDiscovering) { wasDiscovering, discovering in
                // Auto-dismiss once a search kicked off from this sheet finishes, so the
                // user lands back on the map to see results or a "no roads found" banner.
                if wasDiscovering && !discovering {
                    dismiss()
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onFindRoads()
                } label: {
                    HStack(spacing: 8) {
                        if isDiscovering {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "location.magnifyingglass")
                        }
                        Text(isDiscovering ? "Scanning Roads…" : "Find Roads")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Theme.accent)
                .disabled(isDiscovering)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
            }
        }
    }
}

#Preview {
    FindRoadsSheet(isDiscovering: false, onFindRoads: {})
}
