import SwiftUI

/// What the body map colours each muscle by.
enum BodyMapMode: String, CaseIterable, Identifiable {
    case load = "Load", week = "This week", readiness = "Recovery", month = "4 weeks"
    var id: String { rawValue }
}

/// Fill for one muscle on the map: a colour and how strongly to show it (0 = base grey, 1 = full colour).
struct MuscleHighlight: Equatable {
    var color: Color
    var intensity: Double
}

/// Stylised front and back muscle map. Every region is tappable; tapping reports the muscle.
struct BodyMapView: View {
    var highlights: [Muscle: MuscleHighlight]
    var selected: Muscle? = nil
    var showBack = true
    var onTap: ((Muscle) -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            BodySide(regions: BodyMapRegions.front, silhouette: BodyMapRegions.silhouetteFront,
                     highlights: highlights, selected: selected, onTap: onTap)
            if showBack {
                BodySide(regions: BodyMapRegions.back, silhouette: BodyMapRegions.silhouetteBack,
                         highlights: highlights, selected: selected, onTap: onTap)
            }
        }
        .aspectRatio(showBack ? 400 / 440 : 200 / 440, contentMode: .fit)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: highlights)
    }
}

/// Paths built once from the generated outline data.
enum BodyMapRegions {
    struct Region { var muscle: Muscle; var path: Path }

    static let silhouetteFront = smooth(BodyMap2DData.silhouetteFront)
    static let silhouetteBack = smooth(BodyMap2DData.silhouetteBack)
    static let front: [Region] = BodyMap2DData.front.compactMap { r in
        Muscle(rawValue: r.muscle).map { Region(muscle: $0, path: smooth(r.points)) }
    }
    static let back: [Region] = BodyMap2DData.back.compactMap { r in
        Muscle(rawValue: r.muscle).map { Region(muscle: $0, path: smooth(r.points)) }
    }

    /// Closed Catmull-Rom curve through the points, as cubic Béziers.
    static func smooth(_ pts: [CGPoint]) -> Path {
        var path = Path()
        let n = pts.count
        guard n > 2 else { return path }
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }
}

private struct BodySide: View {
    let regions: [BodyMapRegions.Region]
    let silhouette: Path
    let highlights: [Muscle: MuscleHighlight]
    let selected: Muscle?
    let onTap: ((Muscle) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / BodyMap2DData.size.width, geo.size.height / BodyMap2DData.size.height)
            let dx = (geo.size.width - BodyMap2DData.size.width * scale) / 2
            let transform = CGAffineTransform(translationX: dx, y: 0).scaledBy(x: scale, y: scale)
            Canvas { ctx, _ in
                let base = Color.secondary.opacity(0.22)
                ctx.fill(silhouette.applying(transform), with: .color(base))
                ctx.fill(Path(ellipseIn: BodyMap2DData.head).applying(transform), with: .color(base))
                for r in regions {
                    let p = r.path.applying(transform)
                    ctx.fill(p, with: .color(Color.secondary.opacity(0.18)))
                    if let h = highlights[r.muscle], h.intensity > 0 {
                        ctx.fill(p, with: .color(h.color.opacity(0.25 + 0.75 * min(h.intensity, 1))))
                    }
                    ctx.stroke(p, with: .color(.white.opacity(0.7)), lineWidth: 0.8)
                    if r.muscle == selected {
                        ctx.stroke(p, with: .color(.primary), lineWidth: 2)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                guard let onTap else { return }
                let pt = CGPoint(x: (value.location.x - dx) / scale, y: value.location.y / scale)
                if let hit = regions.last(where: { $0.path.contains(pt) }) {
                    Haptics.tap()
                    onTap(hit.muscle)
                }
            })
        }
    }
}

// MARK: - Ready-made highlight sets

enum BodyHighlights {
    /// Muscles a session targets, by planned working sets; completed muscles turn green.
    static func session(_ s: WorkoutSession) -> [Muscle: MuscleHighlight] {
        var planned: [Muscle: Double] = [:]
        var done: [Muscle: Double] = [:]
        for e in s.exercises {
            let credits = ExerciseCatalog.credits(forName: e.name, id: e.catalogID, muscleLabel: e.muscle)
            let total = Double(e.workingSets.count)
            let finished = Double(e.workingSets.filter(\.done).count)
            for (m, c) in credits {
                planned[m, default: 0] += c * total
                done[m, default: 0] += c * finished
            }
        }
        let peak = max(planned.values.max() ?? 1, 1)
        var out: [Muscle: MuscleHighlight] = [:]
        for (m, p) in planned where p > 0 {
            let ratio = (done[m] ?? 0) / p
            out[m] = ratio >= 0.999
                ? MuscleHighlight(color: .green, intensity: 0.5 + 0.5 * p / peak)
                : MuscleHighlight(color: Theme.accent, intensity: 0.3 + 0.7 * p / peak * (1 - ratio * 0.5))
        }
        return out
    }

    /// Weekly sets against each muscle's target band: under = blue, on target = orange, over = red.
    static func volume(_ states: [MuscleState]) -> [Muscle: MuscleHighlight] {
        var out: [Muscle: MuscleHighlight] = [:]
        for s in states {
            let t = s.muscle.weeklyTarget
            if s.setsThisWeek <= 0 { continue }
            if s.setsThisWeek < t.lowerBound {
                out[s.muscle] = MuscleHighlight(color: Theme.accent2, intensity: s.setsThisWeek / t.lowerBound)
            } else if s.setsThisWeek <= t.upperBound {
                out[s.muscle] = MuscleHighlight(color: Theme.accent, intensity: 1)
            } else {
                out[s.muscle] = MuscleHighlight(color: .red, intensity: 1)
            }
        }
        return out
    }

    static func readiness(_ states: [MuscleState]) -> [Muscle: MuscleHighlight] {
        var out: [Muscle: MuscleHighlight] = [:]
        for s in states where s.lastTrained != nil {
            switch s.readiness {
            case .fatigued: out[s.muscle] = MuscleHighlight(color: .red, intensity: 1)
            case .recovering: out[s.muscle] = MuscleHighlight(color: .yellow, intensity: 1)
            case .ready: out[s.muscle] = MuscleHighlight(color: .green, intensity: 0.6)
            }
        }
        return out
    }

    /// Training load on one light-to-dark scale: barely trained is pale, fully trained is deep red, overreached is
    /// darkest. Untrained muscles fade back to pale as the load decays. A balanced body is evenly dark.
    static func load(_ ratios: [Muscle: Double]) -> [Muscle: MuscleHighlight] {
        ratios.mapValues { MuscleHighlight(color: loadColour($0), intensity: 1) }
    }

    /// The load gradient: pale peach (0) to deep crimson (1) to near-black red (1.3 and above).
    static func loadColour(_ ratio: Double) -> Color {
        let stops: [(Double, (Double, Double, Double))] = [
            (0.0, (0.99, 0.90, 0.84)), (0.35, (0.96, 0.66, 0.52)), (0.7, (0.86, 0.33, 0.24)),
            (1.0, (0.64, 0.10, 0.10)), (1.3, (0.36, 0.03, 0.06)),
        ]
        let r = min(max(ratio, 0), 1.3)
        var lower = stops[0], upper = stops[stops.count - 1]
        for k in 1..<stops.count where r <= stops[k].0 { lower = stops[k - 1]; upper = stops[k]; break }
        let t = upper.0 > lower.0 ? (r - lower.0) / (upper.0 - lower.0) : 0
        return Color(red: lower.1.0 + (upper.1.0 - lower.1.0) * t,
                     green: lower.1.1 + (upper.1.1 - lower.1.1) * t,
                     blue: lower.1.2 + (upper.1.2 - lower.1.2) * t)
    }

    /// Share of total training each muscle got over a period, relative to the most trained.
    static func share(_ totals: [Muscle: Double]) -> [Muscle: MuscleHighlight] {
        let peak = max(totals.values.max() ?? 1, 1)
        return totals.filter { $0.value > 0 }.mapValues { MuscleHighlight(color: Theme.accent, intensity: $0 / peak) }
    }
}
