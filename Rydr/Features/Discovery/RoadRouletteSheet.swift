import SwiftUI
import MapKit

/// Spontaneous adventure picker: lets the user select their duration or total distance,
/// spins a roulette through nearby twisty and featured roads with haptics, and presents a picked scenic route.
struct RoadRouletteSheet: View {
    let featured: [FeaturedRoute]
    let algorithmic: [DiscoveredRoad]
    let onSelectRoute: (RoadPreviewItem) -> Void

    @Environment(\.dismiss) private var dismiss

    enum CriteriaMode: String, CaseIterable {
        case duration = "Duration"
        case distance = "Total Distance"
    }

    enum TimeBudget: String, CaseIterable {
        case quick = "30 Mins"
        case standard = "1 Hour"
        case grand = "2+ Hours"

        var minKm: Double {
            switch self {
            case .quick: return 0
            case .standard: return 15
            case .grand: return 40
            }
        }

        var maxKm: Double {
            switch self {
            case .quick: return 30
            case .standard: return 65
            case .grand: return 999
            }
        }
    }

    enum DistanceOption: String, CaseIterable {
        case short = "< 15 mi"
        case medium = "15–30 mi"
        case long = "30–60 mi"
        case grand = "60+ mi"
        case custom = "Custom"

        var rangeMiles: ClosedRange<Double>? {
            switch self {
            case .short: return 0...15
            case .medium: return 15...30
            case .long: return 30...60
            case .grand: return 60...999
            case .custom: return nil
            }
        }
    }

    @State private var criteriaMode: CriteriaMode = .duration
    @State private var selectedBudget: TimeBudget = .standard
    @State private var selectedDistance: DistanceOption = .medium
    @State private var customDistanceMiles: Double = 25
    @State private var isSpinning = false
    @State private var candidateIndex = 0
    @State private var pickedItem: RoadPreviewItem?

    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    private let finishHaptic = UINotificationFeedbackGenerator()

    private var allAvailableItems: [RoadPreviewItem] {
        featured.map { .featured($0) } + algorithmic.map { .discovered($0) }
    }

    private var eligibleItems: [RoadPreviewItem] {
        let all = allAvailableItems
        guard !all.isEmpty else { return [] }

        switch criteriaMode {
        case .duration:
            let filtered = all.filter { item in
                item.lengthKm >= selectedBudget.minKm && item.lengthKm <= selectedBudget.maxKm
            }
            if !filtered.isEmpty { return filtered }
            let fallback = all.filter { $0.lengthKm <= selectedBudget.maxKm }
            return !fallback.isEmpty ? fallback : all

        case .distance:
            if selectedDistance == .custom {
                let targetKm = customDistanceMiles * 1.60934
                let minKm = targetKm * 0.65
                let maxKm = targetKm * 1.35
                let filtered = all.filter { $0.lengthKm >= minKm && $0.lengthKm <= maxKm }
                if !filtered.isEmpty { return filtered }
                return Array(all.sorted { abs($0.lengthKm - targetKm) < abs($1.lengthKm - targetKm) }.prefix(5))
            } else if let range = selectedDistance.rangeMiles {
                let minKm = range.lowerBound * 1.60934
                let maxKm = range.upperBound * 1.60934
                let filtered = all.filter { $0.lengthKm >= minKm && $0.lengthKm <= maxKm }
                if !filtered.isEmpty { return filtered }
                let midKm = (minKm + min(maxKm, 160)) / 2.0
                return Array(all.sorted { abs($0.lengthKm - midKm) < abs($1.lengthKm - midKm) }.prefix(5))
            }
            return all
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Header
                VStack(spacing: 6) {
                    Image(systemName: "dice.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(Theme.featured)

                    Text("Surprise Me Drive")
                        .font(.title2.weight(.bold))

                    Text("Don't know where to drive? Pick your duration or distance and let Rydr choose your adventure.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 14)

                // Criteria Mode Picker (Duration vs Distance)
                Picker("Criteria", selection: $criteriaMode) {
                    ForEach(CriteriaMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)
                .disabled(isSpinning)

                // Sub-picker depending on Criteria Mode
                if criteriaMode == .duration {
                    Picker("Time Budget", selection: $selectedBudget) {
                        ForEach(TimeBudget.allCases, id: \.self) { budget in
                            Text(budget.rawValue).tag(budget)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 24)
                    .disabled(isSpinning)
                } else {
                    VStack(spacing: 10) {
                        Picker("Total Distance", selection: $selectedDistance) {
                            ForEach(DistanceOption.allCases, id: \.self) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(isSpinning)

                        if selectedDistance == .custom {
                            VStack(spacing: 4) {
                                HStack {
                                    Text("Target Distance:")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(customDistanceMiles)) mi (\(Int(customDistanceMiles * 1.60934)) km)")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.featured)
                                }
                                Slider(value: $customDistanceMiles, in: 5...100, step: 5)
                                    .disabled(isSpinning)
                                    .tint(Theme.featured)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 24)
                }

                Spacer()

                // Roulette Display Card
                if let picked = pickedItem, !isSpinning {
                    winnerCard(picked)
                        .transition(.scale.combined(with: .opacity))
                } else if isSpinning, !eligibleItems.isEmpty {
                    spinningCard(eligibleItems[candidateIndex % eligibleItems.count])
                } else {
                    idleCard
                }

                Spacer()

                // Spin Action Button
                Button(action: spinRoulette) {
                    HStack(spacing: 8) {
                        Image(systemName: isSpinning ? "arrow.triangle.2.circlepath" : "dice")
                            .rotationEffect(.degrees(isSpinning ? 360 : 0))
                            .animation(isSpinning ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isSpinning)
                        Text(pickedItem == nil ? "Spin the Wheel" : "Spin Again")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Theme.featured)
                .disabled(isSpinning || eligibleItems.isEmpty)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                haptic.prepare()
            }
        }
    }

    // MARK: - Display Cards

    private var idleCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "questionmark.circle.dashed")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("Ready for a scenic detour?")
                .font(.headline)

            Text("\(eligibleItems.count) twisty routes ready to roll")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .padding(.horizontal, 24)
    }

    private func spinningCard(_ item: RoadPreviewItem) -> some View {
        VStack(spacing: 12) {
            Text(item.name)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .padding(.horizontal, 16)

            Text("\(RydrFormat.distance(item.lengthKm * 1000)) · Score \(Int(item.curvatureScore))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .padding(.horizontal, 24)
    }

    private func winnerCard(_ item: RoadPreviewItem) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.featured)
                Text("YOUR ADVENTURE")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(Theme.featured)
            }

            Text(item.name)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            HStack(spacing: 16) {
                Label(RydrFormat.distance(item.lengthKm * 1000), systemImage: "road.lanes")
                Label("Score \(Int(item.curvatureScore))", systemImage: "waveform.path")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)

            if let blurb = item.blurb, !blurb.isEmpty {
                Text(blurb)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 16)
            }

            Button {
                dismiss()
                onSelectRoute(item)
            } label: {
                Label("Preview & Navigate", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            Color(.secondarySystemBackground),
            in: RoundedRectangle(cornerRadius: Theme.Radius.large)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.large)
                .stroke(Theme.featured.opacity(0.4), lineWidth: 2)
        )
        .shadow(color: Theme.featured.opacity(0.2), radius: 10)
        .padding(.horizontal, 24)
    }

    // MARK: - Spin Logic

    private func spinRoulette() {
        guard !eligibleItems.isEmpty else { return }
        isSpinning = true
        pickedItem = nil

        let totalSteps = 16
        var currentStep = 0
        var interval: TimeInterval = 0.05

        func step() {
            candidateIndex = Int.random(in: 0..<eligibleItems.count)
            haptic.impactOccurred(intensity: 0.7)
            currentStep += 1

            if currentStep >= totalSteps {
                isSpinning = false
                pickedItem = eligibleItems[candidateIndex % eligibleItems.count]
                finishHaptic.notificationOccurred(.success)
            } else {
                interval += 0.02 // Gradual deceleration effect
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
                    step()
                }
            }
        }

        step()
    }
}
