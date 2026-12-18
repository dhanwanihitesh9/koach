import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Environment(AISettings.self) private var settings
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \BodyCheckIn.date, order: .reverse) private var checkIns: [BodyCheckIn]
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var measurements: [BodyMeasurement]
    @Query(sort: \InjuryEntry.startDate, order: .reverse) private var injuries: [InjuryEntry]
    @State private var profile = ProfileStore.load()
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var request = ""
    @State private var focusOverride: String?
    @State private var loading = false
    @State private var error: String?
    @State private var skipTarget: WorkoutSession?
    @State private var skipReason = ""
    @State private var planNotes: [String] = []

    private var days: [Date] {
        let start = Calendar.current.startOfDay(for: .now)
        return (-1..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    private var sessionForDay: WorkoutSession? {
        sessions.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) && $0.status != .skipped }
    }

    private var suggestedFocus: String {
        let before = sessions.filter { $0.date < selectedDay }
        return Stats.nextFocus(after: before, split: profile.split)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    weekStrip
                    if let s = sessionForDay {
                        SessionEditor(session: s, unit: profile.unit, notes: planNotes, planContext: { planContext(for: s.date) },
                                      onSkip: { skipTarget = s })
                    } else {
                        planner
                    }
                    if let error { ErrorCard(message: error) }
                }
                .padding()
            }
            .navigationTitle("Plan")
            .onAppear {
                profile = ProfileStore.load()
                if let day = PlanJump.take() { selectedDay = day }
            }
            .onChange(of: PlanJump.shared.day) { _, _ in
                if let day = PlanJump.take() { selectedDay = day }
            }
            .alert("Skip this session?", isPresented: Binding(get: { skipTarget != nil }, set: { if !$0 { skipTarget = nil } })) {
                TextField("Reason (your coach will ask)", text: $skipReason)
                Button("Skip", role: .destructive) {
                    if let s = skipTarget { WorkoutAlarms.cancel(s) }
                    skipTarget?.status = .skipped
                    skipTarget?.skipReason = skipReason.isEmpty ? "No reason given" : skipReason
                    skipReason = ""
                    skipTarget = nil
                }
                Button("Keep it", role: .cancel) { skipTarget = nil }
            } message: {
                Text("A committed slot is what kept you consistent. If you must skip, log why.")
            }
        }
    }

    private var weekStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(days, id: \.self) { day in
                    let weekday = Calendar.current.component(.weekday, from: day)
                    let training = profile.trainingDays.contains(weekday)
                    let s = sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                    let selected = Calendar.current.isDate(day, inSameDayAs: selectedDay)
                    Button {
                        withAnimation(.snappy) { selectedDay = day; focusOverride = nil }
                        Haptics.tap()
                    } label: {
                        VStack(spacing: 6) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
                            Text(day.formatted(.dateTime.day())).font(.title3.bold())
                            Circle()
                                .fill(dotColor(s, training: training))
                                .frame(width: 7, height: 7)
                        }
                        .frame(width: 52, height: 78)
                        .foregroundStyle(selected ? .white : .primary)
                        .background(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Material.thinMaterial),
                                    in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func dotColor(_ s: WorkoutSession?, training: Bool) -> Color {
        switch s?.status {
        case .completed: .green
        case .locked, .inProgress: Theme.accent
        case .planned: .yellow
        case .skipped: .red
        case nil: training ? .secondary : .clear
        }
    }

    private var planner: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(selectedDay.formatted(date: .complete, time: .omitted)).font(.headline)
            Text("Focus").font(.subheadline.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(profile.split, id: \.self) { f in
                        let active = (focusOverride ?? suggestedFocus) == f
                        Button(f) { focusOverride = f }
                            .buttonStyle(.bordered)
                            .tint(active ? Theme.accent : .secondary)
                    }
                }
            }
            Text("Anything for your coach? (optional)").font(.subheadline.bold())
            TextField("e.g. short on time, left shoulder tight, try lengthened partials", text: $request, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
            if loading {
                LoadingCoach(text: "Koach is checking your muscle recovery, history and goals…")
            } else {
                Button { Task { await planWithAI() } } label: {
                    Label("Plan with AI coach", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .primaryButton().controlSize(.large)
                .disabled(!settings.isConfigured)
                Button { planOffline() } label: {
                    Label("Use my \(focusOverride ?? suggestedFocus) template", systemImage: "list.bullet.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                if !settings.isConfigured {
                    Text("Add your AI key in Settings (gear on Today) for history-aware plans.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    private var sessionDate: Date {
        Calendar.current.date(bySettingHour: profile.sessionHour, minute: profile.sessionMinute, second: 0, of: selectedDay) ?? selectedDay
    }

    private func planContext(for date: Date) -> PlanContext {
        PlanContext(date: date, focus: focusOverride ?? suggestedFocus,
                    history: sessions.filter { $0.date < Calendar.current.startOfDay(for: date) },
                    checkIns: Array(checkIns.prefix(5)), measurements: Array(measurements.prefix(4)), request: request,
                    readiness: DailyReadiness.compute(health: HealthService.shared.snapshot, checkIn: checkIns.first, profile: profile),
                    health: HealthService.shared.snapshot,
                    injuries: injuries.filter(\.isActive), gym: GymStore.active)
    }

    private func planWithAI() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await CoachService(settings: settings).planSession(planContext(for: sessionDate), unit: profile.unit)
            withAnimation { _ = result.plan.makeSession(on: sessionDate, in: context) }
            planNotes = result.notes + result.problems
            request = ""
            error = nil
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func planOffline() {
        let plan = Library.offlinePlan(focus: focusOverride ?? suggestedFocus, history: sessions)
        planNotes = []
        withAnimation { _ = plan.makeSession(on: sessionDate, in: context) }
        Haptics.success()
    }
}

// MARK: - Editing a planned session

struct SessionEditor: View {
    @Bindable var session: WorkoutSession
    let unit: WeightUnit
    var notes: [String] = []
    var planContext: () -> PlanContext
    var onSkip: () -> Void
    @Environment(\.modelContext) private var context
    @State private var editing: ExerciseEntry?
    @State private var addingExercise = false
    @State private var showRefine = false
    @State private var showAccept = false

    private var editable: Bool { session.status == .planned }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text(session.title).font(.title.bold())
                    Text(session.focus).foregroundStyle(.secondary)
                }
                Spacer()
                Text(session.status.label).font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.accent.opacity(0.15), in: .capsule)
            }
            if !session.coachNote.isEmpty { CoachBubble(text: session.coachNote) }
            if editable && !notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(notes, id: \.self) { Label($0, systemImage: "checkmark.shield").font(.caption) }
                }
                .card(tint: .orange)
            }
            BodyMapView(highlights: BodyHighlights.session(session)).frame(height: 190).frame(maxWidth: .infinity)
            MuscleChips(session: session)
            if !session.warmup.isEmpty {
                Label(session.warmup, systemImage: "flame").font(.callout).card()
            }
            ForEach(session.orderedExercises) { e in
                Button { if editable { editing = e } } label: { ExerciseRow(exercise: e, unit: unit) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if editable {
                            Button("Move up") { move(e, by: -1) }
                            Button("Move down") { move(e, by: 1) }
                            Button("Remove", role: .destructive) { context.delete(e) }
                        }
                    }
            }
            if editable {
                Button { addingExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                Button { showRefine = true } label: {
                    Label("Refine with Koach", systemImage: "bubble.left.and.text.bubble.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                Button { showAccept = true } label: {
                    Label("Accept and schedule", systemImage: "calendar.badge.checkmark").frame(maxWidth: .infinity)
                }
                .primaryButton().controlSize(.large)
                Button("Discard and re-plan", role: .destructive) { context.delete(session) }
            } else if session.status == .locked {
                Label("Scheduled for \(session.date.formatted(date: .abbreviated, time: .shortened))", systemImage: "alarm")
                    .font(.callout.bold())
                Button("Change the plan") {
                    WorkoutAlarms.cancel(session)
                    session.status = .planned
                }
            }
            HStack {
                ShareLink(item: ShareFormatter.routine(session, unit: unit)) {
                    Label("Share routine", systemImage: "square.and.arrow.up")
                }
                Spacer()
                if session.status == .planned || session.status == .locked {
                    Button("Skip", role: .destructive, action: onSkip)
                }
            }
        }
        .sheet(item: $editing) { ExerciseEditor(exercise: $0, unit: unit) }
        .sheet(isPresented: $showRefine) { RefinePlanView(session: session, unit: unit, planContext: planContext) }
        .sheet(isPresented: $showAccept) { AcceptPlanSheet(session: session) }
        .sheet(isPresented: $addingExercise) {
            ExerciseEditor(exercise: nil, unit: unit) { new in
                new.order = (session.exercises.map(\.order).max() ?? -1) + 1
                new.session = session
            }
        }
    }

    private func move(_ e: ExerciseEntry, by delta: Int) {
        var list = session.orderedExercises
        guard let i = list.firstIndex(where: { $0 === e }) else { return }
        let j = i + delta
        guard list.indices.contains(j) else { return }
        list.swapAt(i, j)
        for (k, item) in list.enumerated() { item.order = k }
    }
}

struct ExerciseRow: View {
    let exercise: ExerciseEntry
    let unit: WeightUnit

    var body: some View {
        HStack(spacing: 12) {
            if let g = exercise.supersetGroup {
                Text(g).font(.caption.bold()).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Theme.accent2, in: .circle)
            } else {
                Image(systemName: "dumbbell.fill").foregroundStyle(Theme.accent).frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.name).font(.headline)
                Text("\(exercise.warmupSets.isEmpty ? "" : "\(exercise.warmupSets.count)W + ")\(exercise.workingSets.count) × \(exercise.targetReps)\(exercise.targetWeight > 0 ? " @ \(exercise.targetWeight.clean) \(unit.rawValue)" : "") · tempo \(exercise.tempo) · rest \(exercise.restSeconds)s")
                    .font(.caption).foregroundStyle(.secondary)
                if !exercise.technique.isEmpty {
                    Text(exercise.technique).font(.caption.bold()).foregroundStyle(Theme.accent)
                }
            }
            Spacer()
        }
        .card()
    }
}

struct ExerciseEditor: View {
    var exercise: ExerciseEntry?
    let unit: WeightUnit
    var onCreate: ((ExerciseEntry) -> Void)? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var muscle = ""
    @State private var sets = 3
    @State private var reps = "8-10"
    @State private var weight = 0.0
    @State private var tempo = "3-1-1-0"
    @State private var rest = 90
    @State private var superset = ""
    @State private var technique = ""
    @State private var failureLast = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    TextField("Name", text: $name)
                    TextField("Main muscle", text: $muscle)
                }
                Section("Prescription") {
                    Stepper("Sets: \(sets)", value: $sets, in: 1...10)
                    TextField("Reps (e.g. 8-10)", text: $reps)
                    HStack {
                        Text("Weight (\(unit.rawValue))")
                        TextField("0", value: $weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    TextField("Tempo (down-pause-up-pause)", text: $tempo)
                    Stepper("Rest: \(rest)s", value: $rest, in: 15...300, step: 15)
                    TextField("Superset letter (blank for none)", text: $superset)
                    TextField("Technique (drop set, rest-pause…)", text: $technique)
                    Toggle("Last set to failure", isOn: $failureLast)
                }
            }
            .navigationTitle(exercise == nil ? "Add exercise" : "Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(name.isEmpty) }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let e = exercise else { return }
        name = e.name; muscle = e.muscle; sets = e.workingSets.count; reps = e.targetReps; weight = e.targetWeight
        tempo = e.tempo; rest = e.restSeconds; superset = e.supersetGroup ?? ""; technique = e.technique
        failureLast = e.orderedSets.last?.toFailure ?? false
    }

    private func save() {
        let e = exercise ?? ExerciseEntry(order: 0, name: name, muscle: muscle)
        if exercise == nil { context.insert(e); onCreate?(e) }
        e.name = name; e.muscle = muscle; e.targetReps = reps; e.targetWeight = weight; e.tempo = tempo
        e.restSeconds = rest; e.supersetGroup = superset.isEmpty ? nil : superset.uppercased(); e.technique = technique
        let repCount = Int(reps.split(whereSeparator: { !$0.isNumber }).last ?? "") ?? 10
        if exercise == nil { e.catalogID = ExerciseCatalog.match(name: name)?.id }
        var current = e.workingSets
        let offset = e.warmupSets.count
        while current.count > sets, let last = current.popLast() { context.delete(last) }
        while current.count < sets {
            let s = SetEntry(index: offset + current.count, weight: weight, reps: repCount)
            s.restSeconds = rest
            s.exercise = e
            context.insert(s)
            current.append(s)
        }
        for (i, s) in current.enumerated() where !s.done {
            s.weight = weight; s.reps = repCount; s.toFailure = failureLast && i == sets - 1
        }
        dismiss()
    }
}

// MARK: - Muscles a plan targets

struct MuscleChips: View {
    let session: WorkoutSession

    private var targets: [(Muscle, Double)] {
        var credits: [Muscle: Double] = [:]
        for e in session.exercises {
            let sets = Double(e.workingSets.count)
            for (m, c) in ExerciseCatalog.credits(forName: e.name, id: e.catalogID, muscleLabel: e.muscle) {
                credits[m, default: 0] += c * sets
            }
        }
        return credits.sorted { $0.value > $1.value }.prefix(8).map { ($0.key, $0.value) }
    }

    var body: some View {
        if !targets.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(targets, id: \.0) { m, sets in
                        Text("\(m.label) · \(sets.clean)")
                            .font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.accent.opacity(min(0.12 + sets / 30, 0.45)), in: .capsule)
                    }
                }
            }
        }
    }
}

// MARK: - Refine the draft in conversation

struct RefinePlanView: View {
    @Bindable var session: WorkoutSession
    let unit: WeightUnit
    var planContext: () -> PlanContext
    @Environment(AISettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var loading = false
    @State private var error: String?

    private let suggestions = ["Make it shorter, I have 45 minutes", "Swap squats, my knee is sore",
                               "More focus on upper chest", "Add a superset for arms", "Go heavier today"]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(CoachService.describePlan(session)).font(.caption.monospaced()).foregroundStyle(.secondary).card()
                        if session.chat.isEmpty {
                            Text("Tell Koach what to change. It keeps everything else.").foregroundStyle(.secondary)
                            ForEach(suggestions, id: \.self) { s in
                                Button(s) { message = s }.buttonStyle(.bordered).font(.callout)
                            }
                        }
                        ForEach(Array(session.chat.enumerated()), id: \.offset) { _, turn in
                            if turn.fromCoach { CoachBubble(text: turn.text) } else {
                                Text(turn.text).font(.callout.bold()).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        if loading { LoadingCoach(text: "Koach is reworking the plan…") }
                        if let error { ErrorCard(message: error) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding()
                }
                .onChange(of: session.chat.count) { _, _ in withAnimation { proxy.scrollTo("end") } }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("What should change?", text: $message, axis: .vertical).textFieldStyle(.roundedBorder)
                    Button { Task { await send() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(message.isEmpty || loading || !settings.isConfigured)
                }
                .padding()
                .background(.bar)
            }
            .aiConsentGate()
            .navigationTitle("Refine plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func send() async {
        let text = message
        message = ""
        loading = true
        defer { loading = false }
        do {
            let result = try await CoachService(settings: settings).refine(session, message: text, context: planContext(), unit: unit)
            withAnimation { result.plan.apply(to: session, in: context) }
            var reply = result.plan.coachMessage ?? "Done. Have a look at the updated plan."
            if !result.notes.isEmpty { reply += "\n\n" + result.notes.joined(separator: "\n") }
            session.chat += [ChatTurn(fromCoach: false, text: text), ChatTurn(fromCoach: true, text: reply)]
            error = nil
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
            message = text
        }
    }
}

// MARK: - Accept with a date

struct AcceptPlanSheet: View {
    @Bindable var session: WorkoutSession
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Workout time", selection: $date, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: [.date, .hourAndMinute])
                } footer: {
                    Text("Koach sets an alarm an hour before, with snooze, postpone and replan. Missing a scheduled workout costs discipline points.")
                }
                Section {
                    Button {
                        session.date = date
                        withAnimation(.bouncy) { session.status = .locked }
                        Task { await WorkoutAlarms.schedule(session) }
                        Haptics.success()
                        dismiss()
                    } label: {
                        Label("Accept plan", systemImage: "checkmark.seal.fill").frame(maxWidth: .infinity)
                    }
                    .bold()
                }
            }
            .navigationTitle("Schedule workout")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { date = session.date }
        }
        .presentationDetents([.medium])
    }
}
