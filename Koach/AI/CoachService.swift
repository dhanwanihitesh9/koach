import Foundation
import SwiftData

// MARK: - Structured replies the coach returns

struct FoodDTO: Codable {
    struct Item: Codable {
        var name: String
        var calories: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var fiber: Double?
    }
    var items: [Item]
    var note: String?
}

// MARK: - Coach

@MainActor
struct CoachService {
    let settings: AISettings

    var provider: AIProvider {
        get throws {
            try settings.requireConsent()
            return try settings.makeProvider()
        }
    }

    func system(_ task: String) -> String {
        let profile = ProfileStore.load()
        return """
        You are Koach, a personal strength and hypertrophy coach inside an iPhone app for people who \
        train without an in-person coach. Persona: \(settings.coachPersona)
        Base advice on current exercise science (progressive overload, 10-20 hard sets per muscle per week, \
        1-3 RIR on most sets, failure on the last set of isolation work, 2-4 s eccentrics, adequate rest). \
        Never give medical diagnoses; if something sounds like injury, tell them to stop and see a professional.
        Athlete profile:
        \(Self.describe(profile))
        Task: \(task)
        """
    }

    static func describe(_ p: UserProfile) -> String {
        let unit = p.unit.rawValue
        var lines: [String] = []
        func add(_ label: String, _ value: String) { if !value.isEmpty { lines.append("\(label): \(value)") } }

        var about = "\(p.name.isEmpty ? "Athlete" : p.name), \(p.sex.label.lowercased()), age \(p.age)"
        about += ", height \(Int(p.heightCm)) cm, bodyweight \(p.bodyweight.clean)\(unit)"
        if let bf = p.bodyFatPercent { about += ", body fat \(bf.clean)%" }
        lines.append(about)
        add("Occupation", p.occupation)
        add("Daily activity", p.activity.label)

        var goal = "Goal: \(p.goalText)"
        if !p.secondaryGoals.isEmpty { goal += " (also: \(p.secondaryGoals.map(\.label).joined(separator: ", ")))" }
        goal += ". Experience: \(p.experience.label)"
        if let tw = p.targetWeight { goal += ", target \(tw.clean)\(unit)" }
        if let td = p.targetDate { goal += " by \(td.formatted(date: .abbreviated, time: .omitted))" }
        if !p.goalNotes.isEmpty { goal += ". \(p.goalNotes)" }
        lines.append(goal)

        let days = p.trainingDays.sorted().map { Calendar.current.weekdaySymbols[$0 - 1] }.joined(separator: ", ")
        let time = String(format: "%02d:%02d", p.sessionHour, p.sessionMinute)
        lines.append("Training: \(p.trainingYears.clean) years lifting; preferred split (a guideline) \(p.split.joined(separator: " / ")); trains \(days) at \(time) for \(p.sessionLengthMinutes) min")
        lines.append("Training block: week \(p.blockWeek) of \(p.blockLengthWeeks)\(p.isDeloadWeek ? " (DELOAD WEEK)" : "")")
        if !p.lagging.isEmpty { lines.append("Muscles to bring up: \(p.lagging.map(\.label).joined(separator: ", "))") }
        add("Style", p.style)
        add("Equipment", p.equipment)
        add("Current lifts", p.currentLifts)
        add("Favourite exercises", p.favoriteExercises)
        add("Avoid", p.avoidExercises)
        lines.append("Injuries or limits: \(p.injuries.isEmpty ? "none reported" : p.injuries)")
        add("Medical notes", p.medicalNotes)
        lines.append("Sleep target \(p.sleepTargetHours.clean) h, usual stress \(p.stressLevel)/5")
        add("Diet", p.diet)
        add("Allergies", p.allergies)
        add("Supplements", p.supplements)
        lines.append("\(p.mealsPerDay) meals a day; daily targets \(Int(p.calorieTarget)) kcal, \(Int(p.proteinTarget)) g protein, \(Int(p.carbTarget)) g carbs, \(Int(p.fatTarget)) g fat. Weights in \(unit).")
        add("Coach's notes so far", p.coachNotes)
        add("This week's focus", p.weeklyFocus)
        return lines.joined(separator: "\n")
    }

    static func describe(_ s: WorkoutSession) -> String {
        let df = Date.FormatStyle(date: .abbreviated, time: .omitted)
        var lines = ["\(s.date.formatted(df)) - \(s.title) [\(s.status.label)]"]
        for e in s.orderedExercises {
            let sets = e.orderedSets.filter { $0.done && !$0.isWarmup }
                .map { set -> String in
                    var t = "\(set.weight.clean)x\(set.reps)\(set.toFailure ? "F" : "")"
                    if set.wasOverridden, let pw = set.plannedWeight, let pr = set.plannedReps { t += " (planned \(pw.clean)x\(pr))" }
                    return t
                }
            let group = e.supersetGroup.map { " (superset \($0))" } ?? ""
            let id = e.catalogID.map { " [\($0)]" } ?? ""
            lines.append("  \(e.name)\(id)\(group), target \(e.targetReps), tempo \(e.tempo): \(sets.isEmpty ? "not done" : sets.joined(separator: ", "))")
        }
        if s.avgHeartRate != nil || s.activeCalories != nil {
            var hr: [String] = []
            if let v = s.avgHeartRate { hr.append("avg HR \(Int(v))") }
            if let v = s.maxHeartRate { hr.append("max HR \(Int(v))") }
            if let v = s.activeCalories { hr.append("\(Int(v)) active kcal") }
            lines.append("  watch: " + hr.joined(separator: ", "))
        }
        if let r = s.skipReason { lines.append("  skipped: \(r)") }
        if !s.carryForward.isEmpty { lines.append("  carry-forward flags: \(s.carryForward.joined(separator: "; "))") }
        return lines.joined(separator: "\n")
    }

    static func describe(_ c: BodyCheckIn) -> String {
        let df = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return "\(c.date.formatted(df)): sleep \(c.sleepHours.clean) h, soreness \(c.soreness)/5, energy \(c.energy)/5" +
            (c.bodyweight.map { ", weight \($0.clean)" } ?? "") + (c.notes.isEmpty ? "" : ", notes: \(c.notes)")
    }

    // MARK: Gym floor

    func formTip(exercise: ExerciseEntry, setNumber: Int, lastSet: SetEntry?) async throws -> String {
        let last = lastSet.map { "Last set: \($0.weight.clean) x \($0.reps)\($0.toFailure ? " to failure" : "")." } ?? ""
        let prompt = """
        I'm about to do set \(setNumber) of \(exercise.name) (target \(exercise.targetReps) reps at \
        \(exercise.targetWeight.clean), tempo \(exercise.tempo)). \(last)
        In under 60 words: one key technique cue to get more from this set, one injury-prevention check, \
        and whether to adjust the weight.
        """
        return try await provider.complete(system: system("Coach the athlete between sets."),
                                           messages: [AIMessage(role: .user, text: prompt)], json: false)
    }

    func ask(_ question: String, session: WorkoutSession?) async throws -> String {
        let context = session.map { "Current session:\n" + Self.describe($0) } ?? ""
        return try await provider.complete(system: system("Answer the athlete's question briefly and practically."),
                                           messages: [AIMessage(role: .user, text: "\(context)\n\nQuestion: \(question)")],
                                           json: false)
    }

    func weeklyReport(sessions: [WorkoutSession], food: [FoodEntry], checkIns: [BodyCheckIn]) async throws -> String {
        let foodByDay = Dictionary(grouping: food) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
            .map { day, items in
                let kcal = items.reduce(0) { $0 + $1.calories }, prot = items.reduce(0) { $0 + $1.protein }
                return "\(day.formatted(date: .abbreviated, time: .omitted)): \(Int(kcal)) kcal, \(Int(prot)) g protein"
            }
        let prompt = """
        Write a progress report for the last 7 days. Sections: Training, Strength trend, Nutrition, \
        Recovery, Focus for next week (3 bullets). Under 220 words. Use short lines that read well in WhatsApp.
        Sessions:
        \(sessions.map(Self.describe).joined(separator: "\n"))
        Food:
        \(foodByDay.joined(separator: "\n"))
        Check-ins:
        \(checkIns.map(Self.describe).joined(separator: "\n"))
        """
        return try await provider.complete(system: system("Summarize weekly progress."),
                                           messages: [AIMessage(role: .user, text: prompt)], json: false)
    }

    func checkInFeedback(_ c: BodyCheckIn) async throws -> String {
        let prompt = """
        Daily check-in: \(Self.describe(c)). \(c.photo == nil ? "" : "A physique photo is attached.")
        In under 100 words: what this means for today's training (push, hold, or back off), and one \
        observation about physique or posture if a photo is attached. Be encouraging and honest.
        """
        var msg = AIMessage(role: .user, text: prompt)
        if let photo = c.photo { msg.imagesJPEG = [photo] }
        return try await provider.complete(system: system("Read a body check-in."), messages: [msg], json: false)
    }

    // MARK: Body condition

    struct BodyAssessmentDTO: Codable {
        var assessment: String
        var coachNotes: String?
        var laggingMuscles: [String]?
    }

    func bodyAssessment(measurements: [BodyMeasurement], checkIns: [BodyCheckIn]) async throws -> BodyAssessmentDTO {
        guard !measurements.isEmpty else { throw AIError.emptyReply }
        let withPhoto = measurements.filter { $0.frontPhoto != nil || $0.sidePhoto != nil }
        var images: [Data] = []
        var photoNote = "No photos."
        if let now = withPhoto.first {
            images += [now.frontPhoto, now.sidePhoto, now.backPhoto].compactMap { $0 }
            photoNote = "Attached first: latest photos from \(now.date.formatted(date: .abbreviated, time: .omitted)) (front, side, back as available)."
            if withPhoto.count > 1, let then = withPhoto.last, let old = then.frontPhoto ?? then.sidePhoto {
                images.append(old)
                photoNote += " The last image is the earliest photo, from \(then.date.formatted(date: .abbreviated, time: .omitted)), for comparison."
            }
        }
        let prompt = """
        Assess my body condition like my coach doing a weekly check.
        Measurements (newest first):
        \(measurements.map(\.summary).joined(separator: "\n"))
        Recent daily check-ins:
        \(checkIns.map(Self.describe).joined(separator: "\n"))
        \(photoNote)

        In "assessment" (under 180 words, plain text): trend of weight, waist and body fat versus my goal; \
        what the photos show about muscle development, symmetry, posture and leanness (be specific and honest, \
        never mean); whether calories or training should change; one recovery note.
        In "coachNotes": rewrite the running notes about me (under 120 words) keeping what still matters from \
        the existing notes and adding what you learned today: strengths, lagging areas, posture issues, \
        recovery patterns, what works for me. These notes go straight into my workout planner.
        In "laggingMuscles": if photos are attached, up to 4 muscles that look underdeveloped or out of balance \
        compared with the rest of my body, using only these ids: \(Muscle.headline.map(\.rawValue).joined(separator: ", ")). \
        Empty if nothing stands out or there are no photos.
        Return JSON: {"assessment": "...", "coachNotes": "...", "laggingMuscles": ["deltsRear"]}
        """
        var msg = AIMessage(role: .user, text: prompt)
        msg.imagesJPEG = images
        let reply = try await provider.complete(system: system("Assess body condition from measurements and photos."),
                                                messages: [msg], json: true)
        return try Self.decode(BodyAssessmentDTO.self, from: reply)
    }

    // MARK: Food

    func estimateFood(text: String, photo: Data?) async throws -> FoodDTO {
        let prompt = """
        Estimate the nutrition of this food. Description: \(text.isEmpty ? "see photo" : text).
        Split it into separate items. Be realistic about portion sizes. Return JSON:
        {"items": [{"name": "Grilled chicken breast, 150 g", "calories": 248, "protein": 46, "carbs": 0, "fat": 5, "fiber": 0}],
         "note": "one short tip about this meal for the athlete's goal"}
        """
        var msg = AIMessage(role: .user, text: prompt)
        if let photo { msg.imagesJPEG = [photo] }
        let reply = try await provider.complete(system: system("Estimate calories and macros."), messages: [msg], json: true)
        return try Self.decode(FoodDTO.self, from: reply)
    }

    func mealPlan(session: WorkoutSession?, eaten: Macros, request: String) async throws -> String {
        let p = ProfileStore.load()
        let prompt = """
        Build a meal plan for the rest of today. Today's training: \(session.map { "\($0.title) at \($0.date.formatted(date: .omitted, time: .shortened))" } ?? "rest day").
        Already eaten: \(Int(eaten.calories)) kcal, \(Int(eaten.protein)) g protein, \(Int(eaten.carbs)) g carbs, \(Int(eaten.fat)) g fat.
        Targets: \(Int(p.calorieTarget)) kcal, \(Int(p.proteinTarget)) g protein, \(Int(p.carbTarget)) g carbs, \(Int(p.fatTarget)) g fat.
        Extra request: \(request.isEmpty ? "none" : request)
        Give each meal with time, foods with grams, and macros per meal; put carbs around training. \
        End with a short shopping list. Plain text with simple bullets.
        """
        return try await provider.complete(system: system("Plan meals."),
                                           messages: [AIMessage(role: .user, text: prompt)], json: false)
    }

    func nutritionInsights(food: [FoodEntry]) async throws -> String {
        let lines = food.map { "\($0.date.formatted(date: .abbreviated, time: .shortened)) \($0.meal.label): \($0.name), \(Int($0.calories)) kcal, P\(Int($0.protein)) C\(Int($0.carbs)) F\(Int($0.fat))" }
        let prompt = """
        Here is my food log for the past 14 days:
        \(lines.joined(separator: "\n"))
        In under 150 words: am I meeting my targets, what patterns do you see (timing, protein spread, \
        weekends, gaps), and 3 specific changes.
        """
        return try await provider.complete(system: system("Analyse eating habits."),
                                           messages: [AIMessage(role: .user, text: prompt)], json: false)
    }

    // MARK: Helpers

    static func decode<T: Decodable>(_ type: T.Type, from reply: String) throws -> T {
        var text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            text = String(text[start...end])
        }
        do {
            return try JSONDecoder().decode(T.self, from: Data(text.utf8))
        } catch {
            throw AIError.decoding(error.localizedDescription)
        }
    }
}

extension Double {
    /// 80.0 -> "80", 82.5 -> "82.5"
    var clean: String {
        truncatingRemainder(dividingBy: 1) == 0 ? String(Int(self)) : String(format: "%.1f", self)
    }
}

