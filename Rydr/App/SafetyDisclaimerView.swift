import SwiftUI

/// First-launch safety disclaimer modal required by spec §10.
/// Framing is strictly scenic and recreational — never racing or performance competition.
struct SafetyDisclaimerView: View {
    @AppStorage("hasAcceptedDisclaimer") private var hasAcceptedDisclaimer = false
    @Environment(\.dismiss) private var dismiss

    var isReviewMode: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 12)

                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Theme.accent)

                VStack(spacing: 8) {
                    Text("Drive Responsibly")
                        .font(.title.weight(.bold))
                    Text("Rydr is designed for scenic driving and route exploration, not racing.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 18) {
                    ruleItem(
                        icon: "hand.raised.fill",
                        title: "Eyes on the Road",
                        message: "Do not interact with or watch the app while driving. Start recording, lock your phone, and focus on the road."
                    )
                    ruleItem(
                        icon: "speedometer",
                        title: "Obey Traffic Laws",
                        message: "Always follow posted speed limits and local road conditions. Rydr does not endorse or promote reckless driving or speed contests."
                    )
                    ruleItem(
                        icon: "map.fill",
                        title: "Scenic Exploration",
                        message: "Curvature discovery highlights geometry only. Verify road closures, pavement status, and conditions before driving mountain passes."
                    )
                }
                .padding(16)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.medium))

                Spacer()

                Button {
                    hasAcceptedDisclaimer = true
                    dismiss()
                } label: {
                    Text(isReviewMode ? "Done" : "I Understand & Agree")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Theme.accent)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 24)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(!hasAcceptedDisclaimer)
        }
    }

    private func ruleItem(icon: String, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview {
    SafetyDisclaimerView()
}
