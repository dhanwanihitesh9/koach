import SwiftUI
import SwiftData

// MARK: - Today card

struct DisciplineCard: View {
    var report: DisciplineReport

    var body: some View {
        NavigationLink { DisciplineView() } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Discipline", systemImage: "shield.lefthalf.filled").font(.headline)
                    Spacer()
                    Label(report.rank.name, systemImage: report.rank.symbol)
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.18), in: .capsule)
                        .foregroundStyle(Theme.accent)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(report.score)").font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(report.score < 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(Theme.gradient))
                        .contentTransition(.numericText())
                    Text("\(report.weekPoints >= 0 ? "+" : "")\(report.weekPoints) this week")
                        .font(.subheadline.bold())
                        .foregroundStyle(report.weekPoints >= 0 ? .green : .orange)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(report.cleanStreak)").font(.title3.bold().monospacedDigit())
                        Text("clean days").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let next = report.nextRank {
                    let floor = max(report.rank.minScore, 0)
                    ProgressView(value: Double(max(report.score - floor, 0)), total: Double(max(next.minScore - floor, 1))) {
                        Text("\(next.minScore - report.score) to \(next.name)").font(.caption)
                    }
                    .tint(Theme.accent)
                }
                if report.missStreak > 0 {
                    Label("\(report.missStreak) missed in a row. The next miss costs \(min(report.missStreak + 1, DisciplineEngine.Points.missCap) * 10).",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold()).foregroundStyle(.orange)
                } else if report.gapDays >= DisciplineEngine.Points.gapGrace {
                    Label("\(report.gapDays) days with nothing scheduled. Plan a session to stop losing points.",
                          systemImage: "calendar.badge.exclamationmark")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                ForEach(report.events.prefix(3)) { EventRow(event: $0) }
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}

struct EventRow: View {
    var event: DisciplineEvent
    var body: some View {
        HStack {
            Image(systemName: event.symbol).foregroundStyle(event.points >= 0 ? .green : .orange).frame(width: 24)
            VStack(alignment: .leading) {
                Text(event.reason).font(.subheadline)
                Text(event.date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(event.points >= 0 ? "+" : "")\(event.points)").font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(event.points >= 0 ? .green : .orange)
        }
    }
}

// MARK: - Full view

struct DisciplineView: View {
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var profile = ProfileStore.load()

    private var report: DisciplineReport { DisciplineEngine.compute(sessions: sessions, profile: profile) }

    var body: some View {
        let r = report
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: r.rank.symbol).font(.system(size: 40)).foregroundStyle(Theme.gradient)
                    VStack(alignment: .leading) {
                        Text("\(r.score)").font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                        Text(r.rank.name).font(.headline)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(r.cleanStreak) clean days").font(.subheadline.bold())
                        Text("best \(r.bestCleanStreak)").font(.caption).foregroundStyle(.secondary)
                        Text("\(Stats.weekStreak(sessions)) week streak").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Badges") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 16) {
                    ForEach(r.badges) { BadgeView(badge: $0) }
                }
                .padding(.vertical, 6)
            }
            Section("Ranks") {
                ForEach(DisciplineRank.all) { rank in
                    HStack {
                        Label(rank.name, systemImage: rank.symbol)
                            .foregroundStyle(r.score >= rank.minScore ? Theme.accent : .secondary)
                        Spacer()
                        Text("\(rank.minScore)+").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Text("Ranks drop away if your score falls below their level. Milestone badges stay.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("How points work") {
                rule("+10", "Workout done on time (+5 if started over 2 hours late)")
                rule("+3", "Rest day on a planned rest day")
                rule("+15", "Perfect week: every planned session done")
                rule("−2", "Each snooze of a workout alarm")
                rule("−5", "Each postpone")
                rule("−10, −20, −30…", "Each missed or skipped workout in a row, reset by your next finished session")
                rule("−5, −10, −15…", "Each day after 3 days with nothing scheduled or done, until you schedule a session")
            }
            Section("History") {
                if r.events.isEmpty {
                    Text("Schedule and finish sessions to start scoring.").foregroundStyle(.secondary)
                }
                ForEach(r.events.prefix(100)) { EventRow(event: $0) }
            }
        }
        .navigationTitle("Discipline")
        .onAppear { profile = ProfileStore.load() }
    }

    private func rule(_ points: String, _ text: String) -> some View {
        HStack(alignment: .top) {
            Text(points).font(.subheadline.bold().monospacedDigit()).frame(width: 110, alignment: .leading)
                .foregroundStyle(points.hasPrefix("+") ? .green : .orange)
            Text(text).font(.subheadline)
        }
    }
}

struct BadgeView: View {
    var badge: Badge
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: badge.symbol)
                .font(.title)
                .foregroundStyle(badge.earned ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(.quaternary))
                .frame(width: 56, height: 56)
                .background(badge.earned ? Theme.accent.opacity(0.15) : Color.secondary.opacity(0.08), in: .circle)
            Text(badge.name).font(.caption.bold()).multilineTextAlignment(.center)
            Text(badge.detail).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
        }
        .opacity(badge.earned ? 1 : 0.6)
    }
}

// MARK: - Celebrations

@Observable
@MainActor
final class Celebrations {
    static let shared = Celebrations()
    struct Item: Equatable { var title: String; var subtitle: String; var symbol: String }
    var current: Item?

    private let seenKey = "badges.seen"

    func celebrate(_ title: String, subtitle: String, symbol: String = "star.fill") {
        current = Item(title: title, subtitle: subtitle, symbol: symbol)
        Haptics.success()
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            if current?.title == title { current = nil }
        }
    }

    /// Celebrates badges earned since the last check. The first check only records what exists.
    func checkBadges(_ report: DisciplineReport) {
        let earned = Set(report.earnedBadges.map(\.id))
        guard let seen = UserDefaults.standard.stringArray(forKey: seenKey) else {
            UserDefaults.standard.set(Array(earned), forKey: seenKey)
            return
        }
        let new = report.earnedBadges.filter { !seen.contains($0.id) }
        UserDefaults.standard.set(Array(earned), forKey: seenKey)
        if let badge = new.last {
            celebrate(badge.isRank ? "New rank: \(badge.name)" : "Badge: \(badge.name)", subtitle: badge.detail, symbol: badge.symbol)
        }
    }
}

struct CelebrationOverlay: View {
    @State private var center = Celebrations.shared

    var body: some View {
        ZStack {
            if let item = center.current {
                ConfettiView().allowsHitTesting(false).ignoresSafeArea()
                VStack(spacing: 10) {
                    Image(systemName: item.symbol).font(.system(size: 52)).foregroundStyle(Theme.gradient)
                        .symbolEffect(.bounce, options: .repeat(2))
                    Text(item.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(item.subtitle).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: 320)
                .card(tint: Theme.accent)
                .transition(.scale.combined(with: .opacity))
                .onTapGesture { center.current = nil }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: center.current)
    }
}

/// Falling confetti drawn with Canvas; no assets.
struct ConfettiView: View {
    private struct Piece { var x: Double; var speed: Double; var spin: Double; var size: Double; var color: Color; var delay: Double }
    @State private var pieces: [Piece] = (0..<80).map { _ in
        Piece(x: .random(in: 0...1), speed: .random(in: 0.25...0.55), spin: .random(in: -6...6),
              size: .random(in: 6...12),
              color: [Theme.accent, Theme.accent2, .yellow, .green, .pink].randomElement() ?? .orange,
              delay: .random(in: 0...0.8))
    }
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince(start)
                for p in pieces {
                    let tt = max(0, t - p.delay)
                    let y = -20 + tt * p.speed * size.height
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + sin(tt * 3 + p.spin) * 18
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(tt * p.spin))
                    c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)), with: .color(p.color))
                }
            }
        }
    }
}
