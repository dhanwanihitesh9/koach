import Foundation
import SwiftData

// MARK: - Structured plan the coach returns

struct PlanDTO: Codable {
    struct WarmupSet: Codable {
        var reps: Int
        var weight: Double
    }

    struct Exercise: Codable {
        var exerciseId: String?
        var name: String
        var muscle: String
        var supersetGroup: String?
        var warmupSets: [WarmupSet]?
        var sets: Int
        var targetReps: String
        var targetWeight: Double
        var tempo: String
        var restSeconds: Int
        var technique: String?
        var lastSetToFailure: Bool?
        var loadReason: String?
        var cues: String
        var safety: String
    }

    var title: String
    var focus: String
    var rationale: String
    var warmup: String
    var exercises: [Exercise]
    var stretches: [StretchItem]
    var motivation: [String]?
    /// Short conversational reply when the plan is refined in chat.
    var coachMessage: String?
    var estimatedMinutes: Int?
}

/// Everything the planner needs to know, gathered from local data.
struct PlanContext {
    var date: Date
    var focus: String
    var history: [WorkoutSession]
    var checkIns: [BodyCheckIn]
    var measurements: [BodyMeasurement]
    var request: String
    /// Today's readiness (Apple Health and the check-in). Only applies when planning for today.
    var readiness: DailyReadiness? = nil
    var health: HealthSnapshot? = nil
    var injuries: [InjuryEntry] = []
    var gym: GymProfile = GymStore.active

    private var planningToday: Bool { Calendar.current.isDateInToday(date) }

    var poorRecovery: Bool {
        if planningToday, let readiness { return readiness.level == .backOff }
        guard let c = checkIns.first, Calendar.current.isDate(c.date, inSameDayAs: date) || date.timeIntervalSince(c.date) < 36 * 3600
        else { return false }
        return c.sleepHours < 6 || c.soreness >= 4 || c.energy <= 1
    }

    var muscleStates: [MuscleState] { MuscleStats.states(history, now: date, poorRecovery: poorRecovery) }

    var readinessText: String {
        guard planningToday, let readiness else { return "not scored (planning ahead or no data)" }
        return readiness.promptLine + (readiness.level == .push ? " - fine to push for PRs" : "")
    }

    var healthText: String {
        guard let health else { return "not connected; rely on check-ins" }
        var text = health.promptLine
        if !health.otherWorkouts.isEmpty {
            text += ". Other training in the last 3 days (count it toward fatigue; hard cardio stays on separate days): " +
                health.otherWorkouts.joined(separator: "; ")
        }
        return text
    }

    var carryForward: [String] {
        history.first { $0.status == .completed && !$0.carryForward.isEmpty }?.carryForward ?? []
    }
}

// MARK: - Checks the app runs on every plan before showing it

enum PlanValidator {
    struct Result {
        var plan: PlanDTO
        var problems: [String]   // sent back to the model to fix
        var notes: [String]      // shown to the user
    }

    /// Last completed working weight per exercise, keyed by catalog id or lowercased name.
    static func lastWeights(_ history: [WorkoutSession]) -> [String: Double] {
        var result: [String: Double] = [:]
        for s in history where s.status == .completed {
            for e in s.exercises {
                let best = e.sets.filter { $0.done && !$0.isWarmup }.map(\.weight).max()
                guard let best, best > 0 else { continue }
                let key = e.catalogID ?? ExerciseCatalog.match(name: e.name)?.id ?? e.name.lowercased()
                if result[key] == nil { result[key] = best }
            }
        }
        return result
    }

    static func check(_ plan: PlanDTO, context: PlanContext, unit: WeightUnit) -> Result {
        var plan = plan
        var problems: [String] = []
        var notes: [String] = []
        let last = lastWeights(context.history)
        let fatigued = Set(context.muscleStates.filter { $0.readiness == .fatigued }.map(\.muscle))
        let step = unit == .kg ? 2.5 : 5

        for i in plan.exercises.indices {
            var e = plan.exercises[i]
            let match = ExerciseCatalog.match(id: e.exerciseId, name: e.name)
            if let match { e.exerciseId = match.id } else {
                problems.append("\(e.name) is not in the exercise library; use an id from the list.")
            }
            let key = match?.id ?? e.name.lowercased()
            if let prev = last[key], e.targetWeight > prev * 1.1 + 0.01 {
                let capped = (prev * 1.1 / step).rounded(.down) * step
                notes.append("\(e.name): capped at \(capped.clean) \(unit.rawValue), a 10% jump from your last \(prev.clean).")
                e.targetWeight = max(prev, capped)
            }
            if let match, !context.gym.allows(match) {
                problems.append("\(e.name) needs equipment that \(context.gym.name) doesn't have (\(match.equipment)). Pick from the list.")
            }
            if let match {
                let hurt = Set(match.primary).intersection(InjuryRules.blocked(context.injuries))
                if !hurt.isEmpty {
                    problems.append("\(e.name) loads \(hurt.map(\.label).joined(separator: ", ")), which the athlete's injury log says to spare.")
                }
            }
            if let match {
                let hit = Set(match.primary).intersection(fatigued)
                if !hit.isEmpty {
                    problems.append("\(e.name) trains \(hit.map(\.label).joined(separator: ", ")), which was trained hard in the last 24 hours.")
                }
            }
            plan.exercises[i] = e
        }

        let minutes = estimateMinutes(plan)
        let budget = ProfileStore.load().sessionLengthMinutes
        if minutes > Double(budget) * 1.2 {
            problems.append("The plan takes about \(Int(minutes)) minutes but the session is \(budget) minutes.")
        }
        plan.estimatedMinutes = Int(minutes.rounded())
        return Result(plan: plan, problems: problems, notes: notes)
    }

    /// Rough session length: each set about 45 s of work plus its rest, plus warm-up and cool-down.
    static func estimateMinutes(_ plan: PlanDTO) -> Double {
        var seconds = 8.0 * 60 + 5 * 60
        var i = 0
        let ex = plan.exercises
        while i < ex.count {
            var group = [ex[i]]
            if let g = ex[i].supersetGroup {
                while i + 1 < ex.count, ex[i + 1].supersetGroup == g { i += 1; group.append(ex[i]) }
            }
            let rounds = group.map(\.sets).max() ?? 0
            let work = Double(group.reduce(0) { $0 + $1.sets }) * 45
            let warm = Double(group.reduce(0) { $0 + ($1.warmupSets?.count ?? 0) }) * 75
            let rest = Double(rounds) * Double(group.last?.restSeconds ?? 90)
            seconds += work + warm + rest
            i += 1
        }
        return seconds / 60
    }
}

// MARK: - Planner skill

extension CoachService {
    private static let planShape = """
    Return JSON exactly in this shape (weights in the athlete's unit):
    {"title": "Push A", "focus": "Chest, shoulders, triceps", "rationale": "2-4 sentences: why this plan today, \
    naming readiness, weekly volume gaps, carry-forward flags and deload status",
     "warmup": "5 min bike, band pull-aparts x15, arm circles",
     "exercises": [{"exerciseId": "incline_db_press", "name": "Incline dumbbell press", "muscle": "Upper chest",
       "supersetGroup": null,
       "warmupSets": [{"reps": 10, "weight": 14}, {"reps": 5, "weight": 22}],
       "sets": 3, "targetReps": "8-10", "targetWeight": 30, "tempo": "3-1-1-0", "restSeconds": 150,
       "technique": "Last set to failure", "lastSetToFailure": true,
       "loadReason": "history: completed 10,10,10 at 28 last week",
       "cues": "Stretch at the bottom, squeeze at the top", "safety": "Elbows about 45 degrees"}],
     "stretches": [{"name": "Doorway pec stretch", "target": "Chest", "seconds": 30,
       "steps": ["Forearm on frame at shoulder height", "Step through gently"],
       "postureCues": ["Ribs down", "No shoulder shrug"], "symbol": "figure.cooldown"}],
     "motivation": ["Own the negative."],
     "coachMessage": "one or two friendly sentences to the athlete about this plan"}
    Supersets: give paired exercises the same supersetGroup letter and put them next to each other. \
    Warm-up sets only on the first exercise for each muscle group (2-3 ramp-up sets), none on isolation moves after it. \
    Tempo is eccentric-pause-concentric-pause.
    """

    private func plannerSystem() -> String {
        system("Plan training sessions as Koach's workout planner. Follow the planner rules below exactly.") +
            "\n\nPLANNER RULES (skill v\(PlannerSkill.version)):\n" + PlannerSkill.rules
    }

    private func contextText(_ c: PlanContext) -> String {
        let df = Date.FormatStyle(date: .complete, time: .shortened)
        let profile = ProfileStore.load()
        let historyText = c.history.prefix(16).map(Self.describe).joined(separator: "\n")
        let checkText = c.checkIns.prefix(5).map(Self.describe).joined(separator: "\n")
        let flags = c.carryForward
        return """
        Session date: \(c.date.formatted(df)). Focus from the preferred split: \(c.focus).
        Recovery today: \(c.poorRecovery ? "POOR (cut volume 20-30%, no new maxes)" : "normal").
        Readiness score: \(c.readinessText)
        Apple Health: \(c.healthText)
        Training block: week \(profile.blockWeek) of \(profile.blockLengthWeeks)\(profile.isDeloadWeek ? " - DELOAD WEEK" : "").
        Carry-forward flags (hard constraints): \(flags.isEmpty ? "none" : flags.joined(separator: "; "))
        Muscle state (effective sets: primary 1, secondary 0.5):
        \(MuscleStats.promptSummary(c.muscleStates, lagging: profile.lagging))
        4-week balance, average sets per week (bring up the low ones when it fits the split): \(Self.balanceLine(c))
        Recent sessions, newest first (sets are completed weight x reps; "planned" shows overrides):
        \(historyText.isEmpty ? "none yet" : historyText)
        Recent check-ins:
        \(checkText.isEmpty ? "none yet" : checkText)
        Body measurements (newest first):
        \(c.measurements.isEmpty ? "none yet" : c.measurements.prefix(3).map(\.summary).joined(separator: "\n"))
        Injuries and pain (hard constraints until cleared): \(InjuryRules.prompt(c.injuries))
        Gym today: \(c.gym.name), has \(c.gym.summary)\(c.gym.notes.isEmpty ? "" : ". Notes: \(c.gym.notes)")
        Weekly focus from the Sunday check-in: \(profile.weeklyFocus.isEmpty ? "none" : profile.weeklyFocus)
        Exercise library available at this gym (id | name | equipment | muscles). Use only these ids:
        \(ExerciseCatalog.promptList(for: c.gym))
        """
    }

    static func balanceLine(_ c: PlanContext) -> String {
        let month = MuscleStats.volume(c.history, from: c.date.addingTimeInterval(-28 * 86_400), to: c.date)
        guard month.values.reduce(0, +) > 0 else { return "no history yet" }
        let ranked = Muscle.headline.map { ($0, (month[$0] ?? 0) / 4) }.sorted { $0.1 > $1.1 }
        let fmt: ((Muscle, Double)) -> String = { "\($0.0.rawValue) \($0.1.clean)" }
        return "most " + ranked.prefix(4).map(fmt).joined(separator: ", ") + "; least " + ranked.suffix(4).map(fmt).joined(separator: ", ")
    }

    /// Plans a new session, validates it, and asks the model once to fix any problems.
    func planSession(_ c: PlanContext, unit: WeightUnit) async throws -> PlanValidator.Result {
        let prompt = contextText(c) + "\n\nAthlete's request: \(c.request.isEmpty ? "none" : c.request)\n\n" + Self.planShape
        var messages = [AIMessage(role: .user, text: prompt)]
        let reply = try await provider.complete(system: plannerSystem(), messages: messages, json: true)
        var result = PlanValidator.check(try Self.decode(PlanDTO.self, from: reply), context: c, unit: unit)
        if !result.problems.isEmpty {
            messages.append(AIMessage(role: .assistant, text: reply))
            messages.append(AIMessage(role: .user, text: "Fix these problems and return the full corrected plan JSON:\n- " +
                                      result.problems.joined(separator: "\n- ")))
            if let fixed = try? await provider.complete(system: plannerSystem(), messages: messages, json: true),
               let dto = try? Self.decode(PlanDTO.self, from: fixed) {
                let second = PlanValidator.check(dto, context: c, unit: unit)
                result = PlanValidator.Result(plan: second.plan, problems: second.problems, notes: result.notes + second.notes)
            }
        }
        return result
    }

    /// Revises a draft through conversation. Returns the new plan with `coachMessage` as the reply.
    func refine(_ session: WorkoutSession, message: String, context c: PlanContext, unit: WeightUnit) async throws -> PlanValidator.Result {
        var messages = [AIMessage(role: .user, text: contextText(c) + "\n\nCurrent draft plan:\n" + Self.describePlan(session) +
                                  "\n\nThe athlete wants to refine this plan. Keep what they did not ask to change.\n" + Self.planShape)]
        for turn in session.chat {
            messages.append(AIMessage(role: turn.fromCoach ? .assistant : .user, text: turn.text))
        }
        messages.append(AIMessage(role: .user, text: message + "\n\nReply with the full revised plan JSON; put your answer to me in coachMessage."))
        let reply = try await provider.complete(system: plannerSystem(), messages: messages, json: true)
        return PlanValidator.check(try Self.decode(PlanDTO.self, from: reply), context: c, unit: unit)
    }

    static func describePlan(_ s: WorkoutSession) -> String {
        var lines = ["\(s.title) (\(s.focus)). Warm-up: \(s.warmup)"]
        for e in s.orderedExercises {
            let w = e.warmupSets.map { "\($0.weight.clean)x\($0.reps)" }.joined(separator: ", ")
            lines.append("- [\(e.catalogID ?? "?")] \(e.name)\(e.supersetGroup.map { " superset \($0)" } ?? ""): " +
                         "\(e.workingSets.count) x \(e.targetReps) @ \(e.targetWeight.clean), tempo \(e.tempo), rest \(e.restSeconds)s" +
                         (w.isEmpty ? "" : ", warm-up \(w)") + (e.technique.isEmpty ? "" : ", \(e.technique)"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Session reviewer skill

    struct ReviewDTO: Codable {
        var summary: String
        var prs: [String]?
        var carryForward: [String]?
    }

    func review(session: WorkoutSession, previous: [WorkoutSession]) async throws -> ReviewDTO {
        let worked = MuscleStats.volume([session], from: .distantPast, to: .distantFuture)
            .sorted { $0.value > $1.value }.prefix(8)
            .map { "\($0.key.label) \($0.value.clean) sets" }.joined(separator: ", ")
        let prompt = """
        Review this completed session like an expert coach.
        Today:
        \(Self.describe(session))
        Duration: \(session.startedAt.flatMap { s in session.finishedAt.map { Int($0.timeIntervalSince(s) / 60) } }.map { "\($0) min" } ?? "unknown")
        Muscles worked (effective sets): \(worked)
        Previous sessions:
        \(previous.prefix(8).map(Self.describe).joined(separator: "\n"))

        In "summary" (under 150 words, plain text, no headers): how the session went, progress versus previous \
        sessions, muscles hit, effort, and what to push next time.
        In "prs": short strings for weight or rep PRs (empty if none).
        In "carryForward": 0-4 hard constraints for the next plan, e.g. "Hold bench at 80 kg, reps fell on set 3", \
        "Add 2.5 kg to incline press", "Left shoulder felt tight: no overhead pressing next push day".
        Return JSON: {"summary": "...", "prs": ["..."], "carryForward": ["..."]}
        """
        let reply = try await provider.complete(system: system("Review a finished workout as Koach's session reviewer."),
                                                messages: [AIMessage(role: .user, text: prompt)], json: true)
        return try Self.decode(ReviewDTO.self, from: reply)
    }
}

// MARK: - Turning a plan into stored models

extension PlanDTO {
    @MainActor
    func makeSession(on date: Date, in context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(date: date, title: title, focus: focus, coachNote: rationale, warmup: warmup)
        context.insert(session)
        apply(to: session, in: context)
        return session
    }

    /// Replaces the exercises of a draft with this plan's.
    @MainActor
    func apply(to session: WorkoutSession, in context: ModelContext) {
        session.title = title
        session.focus = focus
        session.coachNote = rationale
        session.warmup = warmup
        session.stretches = stretches.isEmpty ? Library.stretches(forFocus: focus) : stretches
        for old in session.exercises { context.delete(old) }
        session.exercises = []
        for (i, e) in exercises.enumerated() {
            let entry = ExerciseEntry(order: i, name: e.name, muscle: e.muscle, supersetGroup: e.supersetGroup,
                                      tempo: e.tempo, targetReps: e.targetReps, targetWeight: e.targetWeight,
                                      restSeconds: e.restSeconds, technique: e.technique ?? "",
                                      cues: e.cues + (e.loadReason.map { "\nWhy this weight: \($0)" } ?? ""),
                                      safety: e.safety)
            entry.catalogID = e.exerciseId ?? ExerciseCatalog.match(name: e.name)?.id
            entry.session = session
            context.insert(entry)
            var index = 0
            for w in e.warmupSets ?? [] {
                let set = SetEntry(index: index, weight: w.weight, reps: w.reps, isWarmup: true)
                set.restSeconds = 60
                set.exercise = entry
                context.insert(set)
                index += 1
            }
            let reps = Int(e.targetReps.split(whereSeparator: { !$0.isNumber }).last ?? "") ?? 10
            for s in 0..<max(1, e.sets) {
                let set = SetEntry(index: index, weight: e.targetWeight, reps: reps,
                                   toFailure: (e.lastSetToFailure ?? false) && s == e.sets - 1)
                set.restSeconds = e.restSeconds
                set.exercise = entry
                context.insert(set)
                index += 1
            }
        }
        if let lines = motivation, !lines.isEmpty {
            UserDefaults.standard.set(lines, forKey: "motivation.\(Int(session.date.timeIntervalSince1970))")
        }
    }
}
