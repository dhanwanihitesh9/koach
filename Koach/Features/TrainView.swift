import SwiftUI
import SwiftData

struct TrainView: View {
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]

    private var active: WorkoutSession? {
        sessions.first { $0.status == .inProgress }
            ?? sessions.first { $0.status == .locked && Calendar.current.isDateInToday($0.date) }
            ?? sessions.first { $0.status == .locked && $0.date > Calendar.current.startOfDay(for: .now) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let s = active {
                    LiveWorkoutView(session: s)
                } else {
                    ContentUnavailableView {
                        Label("No locked session", systemImage: "lock.open")
                    } description: {
                        Text("Plan and lock a session in the Plan tab. Then come back here on the gym floor.")
                    }
                }
            }
            .navigationTitle(active?.title ?? "Train")
        }
    }
}

struct LiveWorkoutView: View {
    @Bindable var session: WorkoutSession
    @Environment(AISettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.date, order: .reverse) private var history: [WorkoutSession]
    @State private var profile = ProfileStore.load()
    @State private var restEnds: Date?
    @State private var restTotal = 90
    @State private var nextUp = ""
    @State private var nextCue = ""
    @State private var voiceOn = VoiceCoach.enabled
    @State private var motivation = Library.motivation.randomElement() ?? ""
    @State private var tipFor: ExerciseEntry?
    @State private var showAsk = false
    @State private var finishing = false
    @State private var showStretches = false

    private var motivationLines: [String] {
        let key = "motivation.\(Int(session.date.timeIntervalSince1970))"
        let custom = UserDefaults.standard.stringArray(forKey: key) ?? []
        return custom.isEmpty ? Library.motivation : custom
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 16) {
                header
                VStack(spacing: 6) {
                    BodyMapView(highlights: BodyHighlights.session(session)).frame(height: 170)
                    Text("Orange: today's targets · Green: finished").font(.caption2).foregroundStyle(.secondary)
                }
                .card()
                Text(motivation)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .card(tint: Theme.accent2)
                    .id(motivation)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                if session.status == .locked {
                    if !session.warmup.isEmpty { Label(session.warmup, systemImage: "flame").font(.callout).card() }
                    Button {
                        WorkoutAlarms.cancel(session)
                        withAnimation { session.status = .inProgress; session.startedAt = .now }
                        Haptics.heavy()
                        VoiceCoach.shared.say("Let's go. " + VoiceCoach.cue(for: currentSet, unit: profile.unit))
                        WidgetSync.refresh(context)
                        WatchLink.shared.push()
                    } label: {
                        Label("Start session", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .primaryButton().controlSize(.large)
                }
                ForEach(groups, id: \.id) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        if let letter = group.letter {
                            Label("Superset \(letter): alternate sets, rest after the pair",
                                  systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.bold()).foregroundStyle(Theme.accent2)
                        }
                        ForEach(group.items) { e in
                            ExerciseCard(exercise: e, unit: profile.unit, enabled: session.status == .inProgress,
                                         lastTime: lastTime(for: e.name), current: currentSet?.exercise === e,
                                         onSetDone: { set in
                                             setDone(set, in: e, group: group)
                                             if let next = currentSet?.exercise {
                                                 withAnimation(.snappy) { proxy.scrollTo(next.persistentModelID, anchor: .top) }
                                             }
                                         },
                                         onTip: { tipFor = e })
                            .id(e.persistentModelID)
                        }
                    }
                }
                if session.status == .inProgress {
                    Button { Task { await finish() } } label: {
                        Label(finishing ? "Wrapping up…" : "Finish session", systemImage: "flag.checkered")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryButton().controlSize(.large).disabled(finishing)
                }
            }
            .padding()
            .padding(.bottom, restEnds == nil ? 0 : 120)
        }
        }
        .overlay(alignment: .bottom) {
            if let restEnds {
                RestTimerView(endsAt: restEnds, total: restTotal, nextUp: nextUp,
                              onAdd: {
                                  let ends = restEnds.addingTimeInterval(15)
                                  self.restEnds = ends; restTotal += 15
                                  Reminders.restDone(in: Int(ends.timeIntervalSinceNow), next: nextUp)
                                  RestActivity.start(session: session, endsAt: ends, total: restTotal, nextUp: nextUp)
                              },
                              onSkip: { self.restEnds = nil; Reminders.cancelRest(); RestActivity.end() },
                              onCountdown: { left in
                                  if left == 10 && restTotal > 20 { VoiceCoach.shared.say("Ten seconds.") }
                                  if left == 0 { VoiceCoach.shared.say("Go. " + nextCue) }
                              })
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    voiceOn.toggle()
                    VoiceCoach.enabled = voiceOn
                    Haptics.tap()
                } label: {
                    Label(voiceOn ? "Mute spoken cues" : "Turn on spoken cues",
                          systemImage: voiceOn ? "speaker.wave.2.fill" : "speaker.slash")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAsk = true } label: { Label("Ask coach", systemImage: "bubble.left.and.text.bubble.right") }
            }
        }
        .sheet(item: $tipFor) { e in TipSheet(exercise: e) .presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showAsk) { AskCoachView(session: session) }
        .sheet(isPresented: $showStretches) { StretchView(session: session) }
        .onAppear { WatchLink.shared.push() }
        .onAppear { profile = ProfileStore.load() }
    }

    private var header: some View {
        HStack(spacing: 20) {
            ZStack {
                RingView(progress: session.progress, lineWidth: 14)
                VStack(spacing: 0) {
                    Text("\(Int(session.progress * 100))%").font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
                    Text("done").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(session.doneSets) of \(session.totalSets) sets").font(.headline)
                Text("\(session.exercises.filter(\.isDone).count) of \(session.exercises.count) exercises").foregroundStyle(.secondary)
                if let start = session.startedAt {
                    Text(start, style: .timer).font(.title3.monospacedDigit().bold()).foregroundStyle(Theme.accent)
                }
            }
            Spacer()
        }
        .card()
    }

    struct ExerciseGroup: Identifiable { var id: String; var letter: String?; var items: [ExerciseEntry] }

    private var groups: [ExerciseGroup] {
        var result: [ExerciseGroup] = []
        for e in session.orderedExercises {
            if let g = e.supersetGroup, let last = result.last, last.letter == g {
                result[result.count - 1].items.append(e)
            } else {
                result.append(ExerciseGroup(id: "\(e.order)-\(e.supersetGroup ?? "")", letter: e.supersetGroup, items: [e]))
            }
        }
        return result
    }

    private func lastTime(for name: String) -> String? {
        for s in history where s.status == .completed && s.persistentModelID != session.persistentModelID {
            if let e = s.exercises.first(where: { $0.name == name }) {
                let sets = e.orderedSets.filter(\.done).map { "\($0.weight.clean)×\($0.reps)" }
                if !sets.isEmpty { return "Last time: " + sets.joined(separator: ", ") }
            }
        }
        return nil
    }

    /// The next set to do. Supersets alternate: round 1 of A1, round 1 of A2, then round 2 of each.
    private var currentSet: SetEntry? {
        for group in groups {
            let pending = group.items.flatMap { e in e.orderedSets.filter { !$0.done } }
            guard !pending.isEmpty else { continue }
            if group.items.count == 1 { return pending.first }
            // Warm-ups first, exercise by exercise.
            for e in group.items { if let w = e.warmupSets.first(where: { !$0.done }) { return w } }
            let rounds = group.items.map { $0.workingSets.count }.max() ?? 0
            for r in 0..<rounds {
                for e in group.items {
                    let sets = e.workingSets
                    if r < sets.count, !sets[r].done { return sets[r] }
                }
            }
        }
        return nil
    }

    private func setDone(_ set: SetEntry, in exercise: ExerciseEntry, group: ExerciseGroup) {
        defer { WatchLink.shared.push() }
        set.done.toggle()
        set.completedAt = set.done ? .now : nil
        guard set.done else { return }
        Haptics.success()
        withAnimation(.snappy) { motivation = motivationLines.randomElement() ?? motivation }

        let next = currentSet
        nextCue = VoiceCoach.cue(for: next, unit: profile.unit)
        if let next, let e = next.exercise {
            let label = next.isWarmup ? "warm-up" : "set \((e.workingSets.firstIndex { $0 === next } ?? 0) + 1)"
            nextUp = "\(e.name), \(label)"
        } else {
            nextUp = "Cool-down stretches"
        }
        // In a superset, go straight to the partner exercise; rest after the round.
        let nextExercise: ExerciseEntry? = next?.exercise
        let nextInGroup: Bool = nextExercise.map { n in group.items.contains { $0 === n } } ?? false
        let lastInGroup: Bool = group.items.last === exercise
        let partnerNext: Bool = !set.isWarmup && group.letter != nil && nextInGroup && nextExercise !== exercise && !lastInGroup
        if partnerNext {
            Haptics.tap()
            VoiceCoach.shared.say("Superset. " + nextCue)
            return
        }
        let rest = set.isWarmup ? (set.restSeconds ?? 60) : (set.restSeconds ?? exercise.restSeconds)
        guard next != nil else {
            VoiceCoach.shared.say(nextCue)
            RestActivity.end()
            return
        }
        restTotal = rest
        let ends = Date.now.addingTimeInterval(TimeInterval(rest))
        withAnimation(.spring) { restEnds = ends }
        Reminders.restDone(in: rest, next: nextUp)
        RestActivity.start(session: session, endsAt: ends, total: rest, nextUp: nextUp)
        VoiceCoach.shared.say(VoiceCoach.restLine(rest))
    }

    private func finish() async {
        finishing = true
        session.finishedAt = .now
        session.status = .completed
        restEnds = nil
        Reminders.cancelRest()
        RestActivity.end()
        if session.stretches.isEmpty { session.stretches = Library.stretches(forFocus: session.focus) }
        Haptics.heavy()
        showStretches = true
        let late = (session.startedAt ?? session.date).timeIntervalSince(session.date) > DisciplineEngine.Points.lateAfter
        Celebrations.shared.celebrate("Session done", subtitle: "+\(late ? DisciplineEngine.Points.late : DisciplineEngine.Points.onTime) discipline points. Now stretch it out.",
                                      symbol: "flag.checkered")
        session.musclesWorkedData = try? JSONEncoder().encode(
            MuscleStats.volume([session], from: .distantPast, to: .distantFuture).keys.map(\.rawValue))
        WidgetSync.refresh(context)
        WatchLink.shared.push()
        await recordHealth()
        if settings.isConfigured {
            let previous = history.filter { $0.status == .completed && $0.persistentModelID != session.persistentModelID }
            if let review = try? await CoachService(settings: settings).review(session: session, previous: previous) {
                var text = review.summary
                if let prs = review.prs, !prs.isEmpty { text += "\n\nPRs: " + prs.joined(separator: "; ") }
                session.summary = text
                session.carryForward = review.carryForward ?? []
            }
        }
        finishing = false
    }

    /// Reads heart rate and energy from a watch or band, then saves the session to Apple Health.
    private func recordHealth() async {
        let health = HealthService.shared
        guard health.enabled, let start = session.startedAt, let end = session.finishedAt else { return }
        let stats = await health.sessionStats(start: start, end: end)
        session.avgHeartRate = stats.avgHeartRate
        session.maxHeartRate = stats.maxHeartRate
        session.activeCalories = stats.activeCalories
        guard !session.savedToHealth else { return }
        let calories = stats.activeCalories ??
            HealthService.estimatedCalories(minutes: end.timeIntervalSince(start) / 60, bodyweightKg: profile.bodyweightKg)
        if (try? await health.saveWorkout(title: session.title, start: start, end: end, calories: calories)) != nil {
            session.savedToHealth = true
        }
    }
}

// MARK: - Exercise card with set checkoff

struct ExerciseCard: View {
    @Bindable var exercise: ExerciseEntry
    let unit: WeightUnit
    let enabled: Bool
    let lastTime: String?
    var current = false
    var onSetDone: (SetEntry) -> Void
    var onTip: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).font(.headline)
                        .strikethrough(exercise.isDone, color: .secondary)
                    Text("\(exercise.targetReps) reps · tempo \(exercise.tempo) · rest \(exercise.restSeconds)s")
                        .font(.caption).foregroundStyle(.secondary)
                    if let lastTime { Text(lastTime).font(.caption2).foregroundStyle(.secondary) }
                }
                Spacer()
                if exercise.isDone {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green).font(.title2)
                        .symbolEffect(.bounce, value: exercise.isDone)
                }
                Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                    Image(systemName: "info.circle").font(.title3)
                }
            }
            if !exercise.technique.isEmpty {
                Label(exercise.technique, systemImage: "bolt.fill").font(.caption.bold()).foregroundStyle(Theme.accent)
            }
            TempoStrip(tempo: exercise.tempo)
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if !exercise.cues.isEmpty { Label(exercise.cues, systemImage: "target").font(.callout) }
                    if !exercise.safety.isEmpty {
                        Label(exercise.safety, systemImage: "cross.case.fill").font(.callout).foregroundStyle(.orange)
                    }
                    Button { onTip() } label: { Label("Coach tip for this set", systemImage: "sparkles") }
                        .font(.callout.bold())
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            ForEach(exercise.orderedSets) { set in
                let label = set.isWarmup ? "W" : "\((exercise.workingSets.firstIndex { $0 === set } ?? 0) + 1)"
                SetRow(entry: set, label: label, unit: unit, enabled: enabled) { onSetDone(set) }
            }
            if enabled {
                Button {
                    let last = exercise.orderedSets.last
                    let s = SetEntry(index: (last?.index ?? -1) + 1, weight: last?.weight ?? exercise.targetWeight, reps: last?.reps ?? 8)
                    s.restSeconds = exercise.restSeconds
                    s.exercise = exercise
                    exercise.modelContext?.insert(s)
                } label: { Label("Add set", systemImage: "plus.circle") }
                    .font(.caption.bold())
            }
        }
        .card(tint: exercise.isDone ? .green : current ? Theme.accent : nil)
    }
}

struct SetRow: View {
    @Bindable var entry: SetEntry
    let label: String
    let unit: WeightUnit
    let enabled: Bool
    var onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(.subheadline.bold().monospacedDigit())
                .frame(width: 26, height: 26)
                .foregroundStyle(entry.isWarmup ? Color.orange : Color.primary)
                .background(entry.done ? Color.green.opacity(0.25) : Color.secondary.opacity(0.15), in: .circle)
            ValueStepper(value: $entry.weight, step: unit == .kg ? 2.5 : 5, suffix: unit.rawValue)
            ValueStepper(value: Binding(get: { Double(entry.reps) }, set: { entry.reps = Int($0) }), step: 1, suffix: "reps")
            Button { entry.toFailure.toggle(); Haptics.tap() } label: {
                Text("F").font(.caption.bold())
                    .frame(width: 26, height: 26)
                    .foregroundStyle(entry.toFailure ? .white : .secondary)
                    .background(entry.toFailure ? Color.red : Color.secondary.opacity(0.15), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("To failure")
            Spacer(minLength: 0)
            Button(action: onToggle) {
                Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 30))
                    .foregroundStyle(entry.done ? .green : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel(entry.done ? "Mark set not done" : "Mark set done")
        }
        .opacity(entry.done ? 0.75 : 1)
    }
}

struct ValueStepper: View {
    @Binding var value: Double
    let step: Double
    let suffix: String

    var body: some View {
        HStack(spacing: 4) {
            Button { value = max(0, value - step); Haptics.tap() } label: { Image(systemName: "minus") }
            VStack(spacing: 0) {
                Text(value.clean).font(.subheadline.bold().monospacedDigit()).contentTransition(.numericText())
                Text(suffix).font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .frame(minWidth: 38)
            Button { value += step; Haptics.tap() } label: { Image(systemName: "plus") }
        }
        .buttonStyle(.borderless)
        .font(.caption.bold())
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.thinMaterial, in: .capsule)
    }
}

/// Visualises the tempo prescription, e.g. 3-1-1-0 -> lower 3 s, pause 1 s, lift 1 s, squeeze 0 s.
struct TempoStrip: View {
    let tempo: String
    var body: some View {
        let parts = tempo.split(separator: "-").map(String.init)
        let labels = ["Lower", "Pause", "Lift", "Top"]
        let colors: [Color] = [Theme.accent, .gray, Theme.accent2, .gray]
        HStack(spacing: 4) {
            ForEach(Array(parts.prefix(4).enumerated()), id: \.offset) { i, p in
                VStack(spacing: 2) {
                    Text("\(p)s").font(.caption2.bold().monospacedDigit())
                    Text(labels[i]).font(.system(size: 9))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(colors[i].opacity(0.15), in: .rect(cornerRadius: 8))
            }
        }
    }
}

struct RestTimerView: View {
    let endsAt: Date
    let total: Int
    let nextUp: String
    var onAdd: () -> Void
    var onSkip: () -> Void
    /// Called with the whole seconds left each time it changes, for spoken cues.
    var onCountdown: (Int) -> Void = { _ in }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left = max(0, endsAt.timeIntervalSince(ctx.date))
            HStack(spacing: 14) {
                ZStack {
                    RingView(progress: left / Double(max(total, 1)), color: Theme.accent2, lineWidth: 6)
                    Text("\(Int(left.rounded(.up)))").font(.headline.monospacedDigit())
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(left > 0 ? "Rest" : "Go!").font(.headline)
                    Text("Next: \(nextUp)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("+15s", action: onAdd).buttonStyle(.bordered)
                Button(left > 0 ? "Skip" : "Done", action: onSkip).buttonStyle(.borderedProminent)
            }
            .card()
            .onChange(of: left == 0) { _, finished in if finished { Haptics.heavy() } }
            .onChange(of: Int(left.rounded(.up))) { _, seconds in onCountdown(seconds) }
        }
    }
}

// MARK: - Coach help on the floor

struct TipSheet: View {
    let exercise: ExerciseEntry
    @Environment(AISettings.self) private var settings
    @State private var tip: String?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !exercise.cues.isEmpty { Label(exercise.cues, systemImage: "target").card() }
                    if !exercise.safety.isEmpty { Label(exercise.safety, systemImage: "cross.case.fill").card(tint: .orange) }
                    if let tip { CoachBubble(text: tip) }
                    else if let error { ErrorCard(message: error) }
                    else if settings.isConfigured { LoadingCoach() }
                }
                .padding()
            }
            .aiConsentGate()
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard settings.isConfigured else { return }
                let next = exercise.orderedSets.first { !$0.done }
                let last = exercise.orderedSets.last { $0.done }
                do {
                    tip = try await CoachService(settings: settings).formTip(
                        exercise: exercise, setNumber: (next?.index ?? 0) + 1, lastSet: last)
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct AskCoachView: View {
    let session: WorkoutSession?
    @Environment(AISettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var thread: [(q: String, a: String)] = []
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if thread.isEmpty {
                        Text("Ask anything: a machine is taken, swap an exercise, a twinge in the elbow, how to set up a lift.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(thread.enumerated()), id: \.offset) { _, item in
                        Text(item.q).font(.callout.bold()).frame(maxWidth: .infinity, alignment: .trailing)
                        CoachBubble(text: item.a)
                    }
                    if loading { LoadingCoach() }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Ask your coach", text: $question, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    Button { Task { await send() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(question.isEmpty || loading || !settings.isConfigured)
                }
                .padding()
                .background(.bar)
            }
            .aiConsentGate()
            .navigationTitle("Ask coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func send() async {
        let q = question
        question = ""
        loading = true
        defer { loading = false }
        do {
            let a = try await CoachService(settings: settings).ask(q, session: session)
            thread.append((q, a))
        } catch {
            thread.append((q, error.localizedDescription))
        }
    }
}
