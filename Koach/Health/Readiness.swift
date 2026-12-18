import SwiftUI

/// Daily readiness, 0 to 100. Uses Apple Health (sleep, HRV, resting heart rate) when a band or watch
/// provides it and the daily check-in (sleep, soreness, energy) otherwise; both blend when present.
struct DailyReadiness: Equatable {
    enum Level: String {
        case push, normal, backOff

        var label: String {
            switch self {
            case .push: "Ready to push"
            case .normal: "Train as planned"
            case .backOff: "Back off today"
            }
        }
        var advice: String {
            switch self {
            case .push: "Recovered well. A good day to chase a rep or load PR."
            case .normal: "Normal recovery. Follow the plan and keep 1 to 2 reps in reserve."
            case .backOff: "Recovery is low. Koach trims volume by 20 to 30% and holds loads today."
            }
        }
        var color: Color {
            switch self {
            case .push: .green
            case .normal: Theme.accent2
            case .backOff: .orange
            }
        }
        var symbol: String {
            switch self {
            case .push: "bolt.heart.fill"
            case .normal: "heart.fill"
            case .backOff: "bed.double.fill"
            }
        }
    }

    struct Factor: Equatable, Identifiable {
        var id: String { label }
        var label: String
        var detail: String
        var score: Double   // 0-100
        var weight: Double
    }

    var score: Int
    var factors: [Factor]
    var usesHealth: Bool
    var usesCheckIn: Bool

    var level: Level { score >= 75 ? .push : score >= 50 ? .normal : .backOff }

    var source: String {
        switch (usesHealth, usesCheckIn) {
        case (true, true): "Apple Health and your check-in"
        case (true, false): "Apple Health"
        default: "your daily check-in"
        }
    }

    var promptLine: String {
        "\(score)/100, \(level.label.lowercased()), from \(source): " +
            factors.map { "\($0.label.lowercased()) \($0.detail)" }.joined(separator: "; ")
    }

    /// Returns nil when there is nothing to go on yet (no wearable data and no check-in today).
    static func compute(health: HealthSnapshot?, checkIn: BodyCheckIn?, profile: UserProfile, now: Date = .now) -> DailyReadiness? {
        let todayCheckIn = checkIn.flatMap { now.timeIntervalSince($0.date) < 20 * 3600 ? $0 : nil }
        var factors: [Factor] = []
        var usedHealth = false

        let target = max(profile.sleepTargetHours, 5)
        if let h = health?.sleepHours {
            factors.append(Factor(label: "Sleep", detail: "\(h.clean) h (Health)", score: sleepScore(h, target: target), weight: 0.3))
            usedHealth = true
        } else if let c = todayCheckIn {
            factors.append(Factor(label: "Sleep", detail: "\(c.sleepHours.clean) h", score: sleepScore(c.sleepHours, target: target), weight: 0.3))
        }
        if let hrv = health?.hrv, let base = health?.hrvBaseline, base > 0 {
            let ratio = hrv / base
            factors.append(Factor(label: "HRV", detail: "\(Int(hrv)) ms vs \(Int(base)) avg",
                                  score: clamp(50 + (ratio - 1) * 250), weight: 0.25))
            usedHealth = true
        }
        if let rhr = health?.restingHR, let base = health?.restingHRBaseline, base > 0 {
            let diff = rhr - base
            factors.append(Factor(label: "Resting HR", detail: "\(Int(rhr)) bpm vs \(Int(base)) avg",
                                  score: clamp(70 - diff * 8), weight: 0.15))
            usedHealth = true
        }
        if let c = todayCheckIn {
            factors.append(Factor(label: "Soreness", detail: "\(c.soreness)/5", score: Double(5 - c.soreness) / 4 * 100, weight: 0.15))
            factors.append(Factor(label: "Energy", detail: "\(c.energy)/5", score: Double(c.energy - 1) / 4 * 100, weight: 0.15))
        }
        guard !factors.isEmpty else { return nil }
        let totalWeight = factors.reduce(0) { $0 + $1.weight }
        let score = factors.reduce(0) { $0 + $1.score * $1.weight } / totalWeight
        return DailyReadiness(score: Int(score.rounded()), factors: factors, usesHealth: usedHealth, usesCheckIn: todayCheckIn != nil)
    }

    private static func sleepScore(_ hours: Double, target: Double) -> Double {
        clamp(100 - max(0, target - hours) * 20)
    }

    private static func clamp(_ v: Double) -> Double { min(100, max(0, v)) }
}

/// The readiness ring and its factors, shown on Today.
struct ReadinessCard: View {
    var readiness: DailyReadiness?
    var healthEnabled: Bool
    var onCheckIn: () -> Void
    var onConnectHealth: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Readiness", systemImage: "waveform.path.ecg").font(.headline)
                Spacer()
                if let r = readiness {
                    Text(r.level.label).font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(r.level.color.opacity(0.2), in: .capsule)
                        .foregroundStyle(r.level.color)
                }
            }
            if let r = readiness {
                HStack(spacing: 16) {
                    ZStack {
                        RingView(progress: Double(r.score) / 100, color: r.level.color, lineWidth: 10)
                        Text("\(r.score)").font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
                    }
                    .frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(r.factors) { f in
                            HStack {
                                Text(f.label).font(.caption.weight(.semibold))
                                Spacer()
                                Text(f.detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Text(r.level.advice).font(.callout)
                Text("From \(r.source).").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Do your morning check-in and Koach scores how ready you are to train.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if readiness?.usesCheckIn != true {
                    Button("Check in", action: onCheckIn).buttonStyle(.bordered)
                }
                if !healthEnabled {
                    Button { onConnectHealth() } label: { Label("Connect Apple Health", systemImage: "heart.text.square") }
                        .buttonStyle(.bordered).tint(.pink)
                }
            }
            .font(.subheadline)
        }
        .card()
    }
}
