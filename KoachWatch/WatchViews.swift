import SwiftUI
import WatchKit

struct WatchRootView: View {
    @Environment(PhoneLink.self) private var link

    var body: some View {
        if let w = link.workout {
            if w.status == "completed" {
                VStack(spacing: 8) {
                    Image(systemName: "flag.checkered").font(.largeTitle).foregroundStyle(WatchTheme.accent)
                    Text("Session done").font(.headline)
                    Text("Stretch it out. Your review is on your iPhone.").font(.footnote)
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            } else {
                WatchWorkoutView(workout: w)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "dumbbell.fill").font(.largeTitle).foregroundStyle(WatchTheme.accent)
                Text("No session today").font(.headline)
                Text("Lock a session in Koach on your iPhone and it shows up here.")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchWorkoutView: View {
    let workout: WatchWorkout
    @Environment(PhoneLink.self) private var link
    @State private var reps = 0
    @State private var weight = 0.0
    @State private var editingFor = ""
    @State private var restEnds: Date?
    @State private var restTotal = 90
    @State private var showList = false

    var body: some View {
        Group {
            if workout.status == "locked" {
                VStack(spacing: 10) {
                    Text(workout.title).font(.headline).multilineTextAlignment(.center)
                    Text("\(workout.allSets.count) sets").font(.footnote).foregroundStyle(.secondary)
                    Button {
                        link.start()
                        WKInterfaceDevice.current().play(.start)
                    } label: { Label("Start", systemImage: "play.fill") }
                    .tint(WatchTheme.accent)
                }
            } else if let restEnds {
                RestView(endsAt: restEnds, total: restTotal, next: workout.current.map { "\($0.exercise.name), \($0.set.label)" } ?? "") {
                    withAnimation { self.restEnds = nil }
                } onAdd: {
                    self.restEnds = restEnds.addingTimeInterval(15); restTotal += 15
                }
                .id(restTotal == 0 ? Date.distantPast : restEnds.addingTimeInterval(-TimeInterval(restTotal)))
            } else if let current = workout.current {
                setView(current.exercise, current.set)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(WatchTheme.accent2)
                    Text("All sets done").font(.headline)
                    Text("Tap Finish session on your iPhone.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(workout.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showList = true } label: { Image(systemName: "list.bullet") }
            }
        }
        .sheet(isPresented: $showList) { WatchSetList(workout: workout) }
    }

    private func setView(_ exercise: WatchWorkout.Exercise, _ set: WatchWorkout.Set) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(exercise.name).font(.headline).lineLimit(2)
                HStack {
                    Text(set.label).font(.footnote.bold()).foregroundStyle(set.isWarmup ? .orange : WatchTheme.accent)
                    if let s = exercise.superset { Text("Superset \(s)").font(.footnote).foregroundStyle(WatchTheme.accent2) }
                    Spacer()
                    Text("\(workout.setsDone)/\(workout.allSets.count)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Adjuster(value: Binding(get: { Double(reps) }, set: { reps = Int($0) }), step: 1, label: set.toFailure ? "reps (fail)" : "reps")
                    Adjuster(value: $weight, step: workout.unit == "kg" ? 2.5 : 5, label: workout.unit)
                }
                Button {
                    complete(exercise, set)
                } label: {
                    Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .tint(WatchTheme.accent)
                if !exercise.tempo.isEmpty {
                    Text("Tempo \(exercise.tempo)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { load(set) }
        .onChange(of: set.id) { load(set) }
    }

    private func load(_ set: WatchWorkout.Set) {
        guard editingFor != set.id else { return }
        editingFor = set.id
        reps = set.reps
        weight = set.weight
    }

    private func complete(_ exercise: WatchWorkout.Exercise, _ set: WatchWorkout.Set) {
        link.complete(set.id, reps: reps, weight: weight)
        WKInterfaceDevice.current().play(.success)
        // In a superset, go straight to the partner exercise; rest after the round.
        if let group = exercise.superset,
           let next = link.workout?.current, next.exercise.id != exercise.id, next.exercise.superset == group,
           let last = workout.exercises.last(where: { $0.superset == group }), last.id != exercise.id {
            return
        }
        guard link.workout?.current != nil else { return }
        restTotal = set.restSeconds
        withAnimation { restEnds = .now.addingTimeInterval(TimeInterval(set.restSeconds)) }
    }
}

struct Adjuster: View {
    @Binding var value: Double
    let step: Double
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value))
                .font(.title3.bold().monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button { value = max(0, value - step) } label: { Image(systemName: "minus") }
                Button { value += step } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(.quaternary, in: .rect(cornerRadius: 10))
    }
}

struct RestView: View {
    let endsAt: Date
    let total: Int
    let next: String
    var onSkip: () -> Void
    var onAdd: () -> Void
    @State private var warned = false
    @State private var buzzed = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let left = max(0, endsAt.timeIntervalSince(ctx.date))
            VStack(spacing: 6) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 6)
                    Circle().trim(from: 0, to: left / Double(max(total, 1)))
                        .stroke(WatchTheme.accent2, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(left > 0 ? "\(Int(left.rounded(.up)))" : "Go!").font(.title.bold().monospacedDigit())
                        Text(left > 0 ? "rest" : "").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 92, height: 92)
                Text("Next: \(next)").font(.caption2).lineLimit(1)
                HStack {
                    Button("+15s", action: onAdd)
                    Button(left > 0 ? "Skip" : "Go", action: onSkip).tint(WatchTheme.accent)
                }
                .controlSize(.small)
            }
            .onChange(of: Int(left.rounded(.up))) { _, s in
                if s == 10, !warned { warned = true; WKInterfaceDevice.current().play(.directionUp) }
                if s == 0, !buzzed { buzzed = true; WKInterfaceDevice.current().play(.stop) }
            }
        }
    }
}

struct WatchSetList: View {
    let workout: WatchWorkout
    @Environment(PhoneLink.self) private var link

    var body: some View {
        List {
            ForEach(link.workout?.exercises ?? workout.exercises) { e in
                Section(e.name) {
                    ForEach(e.sets) { s in
                        Button {
                            if s.done { link.undo(s.id) } else { link.complete(s.id, reps: s.reps, weight: s.weight) }
                        } label: {
                            HStack {
                                Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(s.done ? WatchTheme.accent2 : .secondary)
                                Text(s.label).font(.footnote)
                                Spacer()
                                Text("\(s.reps) × \(s.weight.rounded() == s.weight ? "\(Int(s.weight))" : String(format: "%.1f", s.weight))")
                                    .font(.footnote.monospacedDigit())
                            }
                        }
                    }
                }
            }
        }
    }
}
