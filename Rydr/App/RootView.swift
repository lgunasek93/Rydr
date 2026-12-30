import SwiftUI
import SwiftData

/// Root tab navigation: Record / Discover / Library / Garage (Milestone 0)
/// and First-Launch Safety Disclaimer gate (Milestone 6, plan §10).
struct RootView: View {
    enum Tab: Hashable {
        case drive, garage
    }

    @AppStorage("hasAcceptedDisclaimer") private var hasAcceptedDisclaimer = false
    @AppStorage("app_theme") private var appThemeRaw: String = AppTheme.phoenix.rawValue
    @State private var selection: Tab = .drive
    @State private var showingDisclaimer = false

    private var activeAccent: Color {
        (AppTheme(rawValue: appThemeRaw) ?? .phoenix).accentColor
    }

    var body: some View {
        TabView(selection: $selection) {
            MainDriveView()
                .tabItem { Label("Drive", systemImage: "steeringwheel") }
                .tag(Tab.drive)

            GarageView()
                .tabItem { Label("Garage", systemImage: "car.2") }
                .tag(Tab.garage)
        }
        .tint(activeAccent)
        .onAppear {
            if !hasAcceptedDisclaimer {
                showingDisclaimer = true
            }
        }
        .sheet(isPresented: $showingDisclaimer) {
            SafetyDisclaimerView(isReviewMode: false)
        }
    }
}

#Preview {
    RootView()
        .modelContainer(PersistenceController.preview.container)
}
