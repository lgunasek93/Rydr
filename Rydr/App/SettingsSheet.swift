import SwiftUI

/// Settings sheet: configure road discovery radius, curvature thresholds, tile cache,
/// and review safety rules (Milestone 6).
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("app_theme") private var appThemeRaw: String = AppTheme.phoenix.rawValue

    @State private var showingDisclaimer = false
    @State private var showingCacheClearedAlert = false
    @State private var cacheSummaryText = ""

    private let cache = TileCache()

    var body: some View {
        NavigationStack {
            Form {
                Section("Cockpit & Theme") {
                    Picker("Instrument Theme", selection: $appThemeRaw) {
                        ForEach(AppTheme.allCases) { theme in
                            HStack {
                                Circle()
                                    .fill(theme.accentColor)
                                    .frame(width: 10, height: 10)
                                Text(theme.rawValue)
                            }
                            .tag(theme.rawValue)
                        }
                    }
                }

                Section("Road Discovery Tuning") {
                    DiscoveryTuningView()
                }

                Section("Offline & Storage") {
                    HStack {
                        Text("Cached Road Tiles")
                        Spacer()
                        Text(cacheSummaryText)
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive, action: clearCache) {
                        Label("Clear Cached Road Tiles", systemImage: "trash")
                    }
                }

                Section("Safety & Information") {
                    Button {
                        showingDisclaimer = true
                    } label: {
                        HStack {
                            Label("Safety Guidelines", systemImage: "shield")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack {
                        Text("App Version")
                        Spacer()
                        Text("1.0 (Build 1)")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Architecture")
                        Spacer()
                        Text("100% On-Device (v1)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                updateCacheSummary()
            }
            .sheet(isPresented: $showingDisclaimer) {
                SafetyDisclaimerView(isReviewMode: true)
            }
            .alert("Tile Cache Cleared", isPresented: $showingCacheClearedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Road tiles will be downloaded afresh during your next discovery search.")
            }
        }
    }


    private func updateCacheSummary() {
        cacheSummaryText = cache.cacheSummary()
    }

    private func clearCache() {
        cache.clear()
        updateCacheSummary()
        showingCacheClearedAlert = true
    }
}

#Preview {
    SettingsSheet()
}
