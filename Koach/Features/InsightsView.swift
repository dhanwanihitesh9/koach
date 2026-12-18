import SwiftUI
import SwiftData
import Charts

/// The training-progress page shown inside the Me tab.
struct ProgressContent: View {
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var profile = ProfileStore.load()
    @State private var lift: String = ""

    private var completed: [WorkoutSession] { sessions.filter { $0.status == .completed } }

    private var liftNames: [String] {
        let counts = Dictionary(completed.flatMap { $0.exercises.map(\.name) }.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    struct Point: Identifiable { var id = UUID(); var date: Date; var value: Double; var label: String = "" }

    private var weeklyVolume: [Point] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: completed) { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        return grouped.map { Point(date: $0.key, value: $0.value.reduce(0) { $0 + $1.volume }) }.sorted { $0.date < $1.date }
    }

    private func e1rm(for name: String) -> [Point] {
        completed.compactMap { s -> Point? in
            let best = s.exercises.filter { $0.name == name }.flatMap(\.sets).filter(\.done).map(\.estimated1RM).max()
            return best.map { Point(date: s.date, value: $0) }
        }
        .sorted { $0.date < $1.date }
    }

    private var muscleSets: [Point] {
        let weekAgo = Date.now.addingTimeInterval(-7 * 86400)
        let sets = completed.filter { $0.date > weekAgo }.flatMap(\.exercises).map { ($0.muscle, $0.sets.filter(\.done).count) }
        return Dictionary(sets, uniquingKeysWith: +).map { Point(date: .now, value: Double($0.value), label: $0.key) }
            .sorted { $0.value > $1.value }
    }

    private var prs: [(String, SetEntry, Date)] {
        var best: [String: (SetEntry, Date)] = [:]
        for s in completed {
            for e in s.exercises {
                for set in e.sets where set.done && (best[e.name] == nil || set.estimated1RM > best[e.name]!.0.estimated1RM) {
                    best[e.name] = (set, s.date)
                }
            }
        }
        return best.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.2 > $1.2 }
    }

    var body: some View {
            ScrollView {
                VStack(spacing: 16) {
                    if completed.isEmpty {
                        ContentUnavailableView("No sessions yet", systemImage: "chart.line.uptrend.xyaxis",
                                               description: Text("Finish your first session and your progress shows up here."))
                    } else {
                        HStack(spacing: 12) {
                            StatTile(title: "Sessions", value: "\(completed.count)", symbol: "dumbbell.fill")
                            StatTile(title: "Week streak", value: "\(Stats.weekStreak(sessions))", symbol: "flame.fill", color: Theme.accent2)
                        }
                        strengthCard
                        volumeCard
                        muscleCard
                        prCard
                    }
                    historyCard
                }
                .padding()
            }
            .onAppear {
                profile = ProfileStore.load()
                if lift.isEmpty { lift = liftNames.first ?? "" }
            }
    }

    private var strengthCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Estimated 1RM").font(.headline)
                Spacer()
                Picker("Lift", selection: $lift) { ForEach(liftNames, id: \.self) { Text($0).tag($0) } }
                    .pickerStyle(.menu)
            }
            Chart(e1rm(for: lift)) { p in
                LineMark(x: .value("Date", p.date), y: .value("e1RM", p.value)).interpolationMethod(.catmullRom)
                PointMark(x: .value("Date", p.date), y: .value("e1RM", p.value))
            }
            .foregroundStyle(Theme.accent)
            .frame(height: 180)
        }
        .card()
    }

    private var volumeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Weekly volume (\(profile.unit.rawValue))").font(.headline)
            Chart(weeklyVolume) { p in
                BarMark(x: .value("Week", p.date, unit: .weekOfYear), y: .value("Volume", p.value))
                    .foregroundStyle(Theme.gradient)
                    .cornerRadius(6)
            }
            .frame(height: 160)
        }
        .card()
    }

    private var muscleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hard sets per muscle, last 7 days").font(.headline)
            Text("Aim for about 10-20 per muscle per week.").font(.caption).foregroundStyle(.secondary)
            Chart(muscleSets) { p in
                BarMark(x: .value("Sets", p.value), y: .value("Muscle", p.label))
                    .foregroundStyle(p.value >= 10 ? Color.green : Theme.accent)
                RuleMark(x: .value("Target", 10)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4]))
            }
            .frame(height: CGFloat(max(muscleSets.count, 1)) * 28 + 20)
        }
        .card()
    }

    private var prCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Personal bests").font(.headline)
            ForEach(prs.prefix(8), id: \.0) { name, set, date in
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                    Text(name).lineLimit(1)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(set.weight.clean) × \(set.reps)").monospacedDigit().bold()
                        Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
            }
        }
        .card()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("History").font(.headline)
            ForEach(sessions.filter { $0.status == .completed || $0.status == .skipped }.prefix(30)) { s in
                NavigationLink { SessionDetailView(session: s, unit: profile.unit) } label: {
                    HStack {
                        Image(systemName: s.status == .completed ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(s.status == .completed ? .green : .red)
                        VStack(alignment: .leading) {
                            Text(s.title).bold()
                            Text(s.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(s.doneSets) sets").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }
}

struct SessionDetailView: View {
    let session: WorkoutSession
    let unit: WeightUnit
    @State private var cardImage: Image?

    var body: some View {
        List {
            if let summary = session.summary { Section("Coach summary") { Text(summary) } }
            if !session.carryForward.isEmpty {
                Section("Notes for the next plan") { ForEach(session.carryForward, id: \.self) { Text($0) } }
            }
            if let reason = session.skipReason { Section("Skipped") { Text(reason) } }
            ForEach(session.orderedExercises) { e in
                Section(e.name) {
                    ForEach(e.orderedSets) { s in
                        HStack {
                            Text("Set \(s.index + 1)")
                            Spacer()
                            Text("\(s.weight.clean) \(unit.rawValue) × \(s.reps)\(s.toFailure ? " (failure)" : "")").monospacedDigit()
                            Image(systemName: s.done ? "checkmark.circle.fill" : "circle").foregroundStyle(s.done ? .green : .secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(session.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ShareLink("Share as text", item: ShareFormatter.result(session, unit: unit))
                    if let cardImage {
                        ShareLink("Share as image", item: cardImage, preview: SharePreview(session.title, image: cardImage))
                    }
                } label: { Image(systemName: "square.and.arrow.up") }
            }
        }
        .onAppear { cardImage = SessionShareCard(session: session, unit: unit).renderImage() }
    }
}
