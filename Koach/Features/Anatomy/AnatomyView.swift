import SwiftUI
import SwiftData

/// The muscle map screen: what you trained, what's recovering, and how balanced your training is.
struct AnatomyView: View {
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var mode: BodyMapMode = .load
    @State private var style: Style = .map
    @State private var selected: Muscle?
    @State private var profile = ProfileStore.load()

    enum Style: String, CaseIterable, Identifiable { case map = "Map", body3D = "3D body", photo = "360 photo"; var id: String { rawValue } }

    private var states: [MuscleState] { MuscleStats.states(sessions) }
    private var month: [Muscle: Double] {
        MuscleStats.volume(sessions, from: .now.addingTimeInterval(-28 * 86_400), to: .now.addingTimeInterval(86_400))
    }

    private var loadRatios: [Muscle: Double] { MuscleStats.loadRatio(MuscleStats.load(sessions)) }

    private var highlights: [Muscle: MuscleHighlight] {
        switch mode {
        case .load: BodyHighlights.load(loadRatios)
        case .week: BodyHighlights.volume(states)
        case .readiness: BodyHighlights.readiness(states)
        case .month: BodyHighlights.share(month)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("View", selection: $style) { ForEach(Style.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                if style != .photo {
                    Picker("Colour by", selection: $mode) { ForEach(BodyMapMode.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                }
                Group {
                    switch style {
                    case .map:
                        BodyMapView(highlights: highlights, selected: selected) { m in
                            withAnimation(.snappy) { selected = selected == m ? nil : m }
                        }
                        .frame(maxHeight: 420)
                    case .body3D:
                        Body3DView(highlights: highlights, selected: $selected)
                            .frame(height: 540)
                    case .photo:
                        PhotoTurntableView()
                            .frame(height: 540)
                    }
                }
                .frame(maxWidth: .infinity)
                .card()
                if style == .photo {
                    Text("Reference photos. Drag to turn the figure. Training colours show on the Map and 3D body.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    legend
                }
                if mode == .load { LoadEvennessCard(ratios: loadRatios) }
                if let selected { MuscleDetailCard(muscle: selected, state: states.first { $0.muscle == selected },
                                                   monthSets: month[selected] ?? 0, loadRatio: loadRatios[selected] ?? 0) }
                BalanceCard(month: month, lagging: profile.lagging)
            }
            .padding()
        }
        .onAppear { profile = ProfileStore.load() }
    }

    @ViewBuilder private var legend: some View {
        HStack(spacing: 14) {
            switch mode {
            case .load:
                Text("Light").font(.caption)
                LinearGradient(colors: stride(from: 0.0, through: 1.3, by: 0.1).map { BodyHighlights.loadColour($0) },
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 110, height: 8).clipShape(.capsule)
                Text("Dark = overreached").font(.caption)
            case .week:
                dot(Theme.accent2, "Under target"); dot(Theme.accent, "On target"); dot(.red, "Over")
            case .readiness:
                dot(.green, "Ready"); dot(.yellow, "Recovering"); dot(.red, "Fatigued")
            case .month:
                dot(Theme.accent, "Darker = trained more")
            }
            Spacer()
            Text("Tap a muscle").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func dot(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.caption) }
    }
}

struct MuscleDetailCard: View {
    let muscle: Muscle
    let state: MuscleState?
    let monthSets: Double
    var loadRatio: Double = 0

    private var exercises: [CatalogExercise] {
        ExerciseCatalog.all.filter { $0.primary.contains(muscle) }.prefix(6).map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(muscle.label).font(.title3.bold())
                Spacer()
                if let s = state { Text(s.readiness.label).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.accent.opacity(0.15), in: .capsule) }
            }
            Text(muscle.anatomicalName).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Circle().fill(BodyHighlights.loadColour(loadRatio)).frame(width: 10, height: 10)
                Text("Training load \(Int((loadRatio * 100).rounded()))% of a full week\(loadRatio > 1.2 ? ", overreaching: ease off" : loadRatio < 0.3 ? ", fading: train it soon" : "")")
                    .font(.callout)
            }
            if let s = state {
                let t = s.muscle.weeklyTarget
                Text("\(s.setsThisWeek.clean) sets in the last 7 days (target \(Int(t.lowerBound)) to \(Int(t.upperBound))), \(monthSets.clean) in 4 weeks.")
                    .font(.callout)
                if let last = s.lastTrained {
                    Text("Last trained \(last.formatted(.relative(presentation: .named))).").font(.callout).foregroundStyle(.secondary)
                }
            }
            if !exercises.isEmpty {
                Text("Trains it best").font(.caption.bold()).foregroundStyle(.secondary)
                Text(exercises.map(\.name).joined(separator: " · ")).font(.caption)
            }
        }
        .card(tint: Theme.accent)
    }
}

/// Most and least trained muscles over 4 weeks, and a simple balance score.
struct BalanceCard: View {
    let month: [Muscle: Double]
    let lagging: Set<Muscle>

    /// Weekly average against the lower end of each muscle's target.
    private var coverage: [(Muscle, Double)] {
        Muscle.headline.map { m -> (Muscle, Double) in (m, (month[m] ?? 0) / 4 / m.weeklyTarget.lowerBound) }
    }

    /// Share of headline muscles averaging at least their minimum weekly sets.
    private var score: Int {
        let c = coverage
        guard !c.isEmpty else { return 0 }
        return Int((Double(c.filter { $0.1 >= 1 }.count) / Double(c.count) * 100).rounded())
    }

    var body: some View {
        let sorted = coverage.sorted { $0.1 > $1.1 }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Balance, last 4 weeks", systemImage: "scalemass").font(.headline)
                Spacer()
                Text("\(score)%").font(.title2.bold().monospacedDigit())
            }
            Text("Share of your main muscles getting at least their minimum weekly sets.")
                .font(.caption).foregroundStyle(.secondary)
            if month.values.reduce(0, +) == 0 {
                Text("Finish a few workouts and your balance shows up here.").font(.callout)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    column("Most trained", sorted.prefix(4).map { $0 })
                    column("Needs more", sorted.suffix(4).reversed().map { $0 })
                }
                if !lagging.isEmpty {
                    Text("Bringing up: \(lagging.map(\.label).sorted().joined(separator: ", "))")
                        .font(.caption.bold()).foregroundStyle(Theme.accent)
                }
                Text("Koach uses this when planning, to even out the muscles that fall behind.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func column(_ title: String, _ items: [(Muscle, Double)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(items, id: \.0) { m, c in
                HStack {
                    Text(m.label).font(.callout)
                    Spacer()
                    Text("\(((month[m] ?? 0) / 4).clean)/wk").font(.caption.monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}


/// How evenly the headline muscles carry load. A balanced body shows one even, dark shade.
struct LoadEvennessCard: View {
    let ratios: [Muscle: Double]

    private var values: [(Muscle, Double)] { Muscle.headline.map { ($0, min(ratios[$0] ?? 0, 1.3)) } }

    /// 100 when every headline muscle sits at the same load, lower as the spread grows.
    private var evenness: Int {
        let v = values.map(\.1)
        guard let maxV = v.max(), maxV > 0.05 else { return 0 }
        let mean = v.reduce(0, +) / Double(v.count)
        let sd = sqrt(v.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(v.count))
        return max(0, min(100, Int((100 * (1 - sd / max(mean, 0.01))).rounded())))
    }

    var body: some View {
        let light = values.filter { $0.1 < 0.3 }.map(\.0.label)
        let dark = values.filter { $0.1 > 1.2 }.map(\.0.label)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Evenness").font(.headline)
                Spacer()
                Text("\(evenness)").font(.title3.bold().monospacedDigit())
            }
            if !light.isEmpty { Text("Fading: \(light.joined(separator: ", "))").font(.caption) }
            if !dark.isEmpty { Text("Overreaching: \(dark.joined(separator: ", "))").font(.caption).foregroundStyle(.red) }
            if light.isEmpty && dark.isEmpty { Text("Every main muscle is carrying a similar load.").font(.caption) }
        }
        .card()
    }
}
