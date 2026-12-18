import SwiftUI
import SwiftData

/// Weekly sets per muscle against the 10-20 set target, with readiness. The anatomy body (Phase 2) builds on this.
struct MuscleBalanceCard: View {
    let sessions: [WorkoutSession]
    @State private var showAll = false

    private var states: [MuscleState] {
        let all = MuscleStats.states(sessions)
        return showAll ? all : all.filter { Muscle.headline.contains($0.muscle) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Muscle balance, last 7 days", systemImage: "figure.arms.open").font(.headline)
                Spacer()
                Button(showAll ? "Less" : "All") { withAnimation(.snappy) { showAll.toggle() } }.font(.caption.bold())
            }
            BodyMapView(highlights: BodyHighlights.load(MuscleStats.loadRatio(MuscleStats.load(sessions)))).frame(height: 160)
            Text("Darker = more recent training. Muscles fade if you leave them; an even shade means a balanced body.")
                .font(.caption2).foregroundStyle(.secondary)
            ForEach(states) { s in
                HStack(spacing: 8) {
                    Circle().fill(color(s.readiness)).frame(width: 8, height: 8)
                    Text(s.muscle.label).font(.caption).frame(width: 130, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        let t = s.muscle.weeklyTarget
                        let scale = geo.size.width / (t.upperBound * 1.25)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.12))
                            Rectangle().fill(Color.green.opacity(0.15))
                                .frame(width: (t.upperBound - t.lowerBound) * scale)
                                .offset(x: t.lowerBound * scale)
                            Capsule().fill(Theme.gradient)
                                .frame(width: min(s.setsThisWeek, t.upperBound * 1.25) * scale)
                                .animation(.spring, value: s.setsThisWeek)
                        }
                    }
                    .frame(height: 8)
                    Text(s.setsThisWeek.clean).font(.caption.monospacedDigit().bold()).frame(width: 28, alignment: .trailing)
                }
            }
            HStack(spacing: 12) {
                legend(.green, "Ready"); legend(.yellow, "Recovering"); legend(.red, "Fatigued")
                Spacer()
                Text("Shaded: target sets").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func color(_ r: Readiness) -> Color {
        switch r { case .ready: .green; case .recovering: .yellow; case .fatigued: .red }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 6, height: 6); Text(t).font(.caption2).foregroundStyle(.secondary) }
    }
}
