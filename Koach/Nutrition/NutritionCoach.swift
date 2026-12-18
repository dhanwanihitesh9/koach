import Foundation

// MARK: - Targets that follow the training day

/// Daily targets adjusted for whether today is a training day: more carbs around training,
/// fewer on rest days, protein constant.
struct DayTargets {
    var macros: Macros
    var training: Bool

    static func make(_ profile: UserProfile, training: Bool) -> DayTargets {
        var m = profile.targets
        if !training {
            let cut = (m.carbs * 0.2).rounded()
            m.carbs -= cut
            m.calories -= cut * 4
        }
        return DayTargets(macros: m, training: training)
    }
}

// MARK: - Nutrient gaps tied to training

struct NutrientGap: Identifiable, Codable, Hashable {
    var id: String { nutrient + why }
    var nutrient: String
    var why: String
    var fix: String
    var urgent: Bool? = nil
}

enum NutritionCheck {
    /// Gaps the app can see on its own from today's log and today's session.
    static func gaps(day: Date, food: [FoodEntry], session: WorkoutSession?, profile: UserProfile, now: Date = .now) -> [NutrientGap] {
        let cal = Calendar.current
        let items = food.filter { cal.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
        let training = session != nil && session?.status != .skipped
        let targets = DayTargets.make(profile, training: training).macros
        let eaten = items.reduce(Macros.zero) {
            Macros(calories: $0.calories + $1.calories, protein: $0.protein + $1.protein, carbs: $0.carbs + $1.carbs, fat: $0.fat + $1.fat)
        }
        let isToday = cal.isDateInToday(day)
        let hour = isToday ? cal.component(.hour, from: now) : 23
        let dayShare = min(1, max(0.25, Double(hour - 7) / 14))   // how much of the day has passed
        var gaps: [NutrientGap] = []

        // Protein against the pace of the day.
        if eaten.protein < targets.protein * dayShare * 0.8 {
            let left = Int(targets.protein - eaten.protein)
            gaps.append(NutrientGap(nutrient: "Protein",
                                    why: "\(Int(eaten.protein)) of \(Int(targets.protein)) g so far. Muscle repair needs 1.6 to 2.2 g per kg a day.",
                                    fix: "\(left) g to go: about \(max(1, left / 35)) more protein-rich meals (curd, paneer, eggs, chicken, whey).",
                                    urgent: hour >= 18))
        }

        // Protein spread: 3 to 5 feedings of about 0.3 g/kg each.
        let feeding = max(20, profile.bodyweightKg * 0.3)
        let meals = Dictionary(grouping: items) { cal.component(.hour, from: $0.date) / 3 }
            .values.map { $0.reduce(0) { $0 + $1.protein } }
        let goodFeedings = meals.filter { $0 >= feeding * 0.8 }.count
        if hour >= 15 && goodFeedings < 2 {
            gaps.append(NutrientGap(nutrient: "Protein spread",
                                    why: "Only \(goodFeedings) meal\(goodFeedings == 1 ? "" : "s") with about \(Int(feeding)) g protein. Spreading it over 4 or more meals builds more muscle.",
                                    fix: "Make the next meals each carry about \(Int(feeding)) g protein."))
        }

        if let s = session, training {
            // Carbs before training.
            let before = items.filter { $0.date < s.date && $0.date > s.date.addingTimeInterval(-4 * 3600) }
            if (isToday ? now > s.date.addingTimeInterval(-90 * 60) : true) && before.reduce(0, { $0 + $1.carbs }) < 30 {
                gaps.append(NutrientGap(nutrient: "Pre-workout carbs",
                                        why: "Little fuel in the 4 hours before \(s.title).",
                                        fix: "30 to 60 g carbs 1 to 3 hours before: a banana and oats, rice, or toast with honey.",
                                        urgent: s.status == .locked && s.date > now))
            }
            // Protein after training.
            if s.status == .completed, let end = s.finishedAt {
                let after = items.filter { $0.date >= end && $0.date <= end.addingTimeInterval(3 * 3600) }
                if after.reduce(0, { $0 + $1.protein }) < 20 && now > end.addingTimeInterval(90 * 60) {
                    gaps.append(NutrientGap(nutrient: "Post-workout protein",
                                            why: "No protein logged within 3 hours of finishing \(s.title).",
                                            fix: "25 to 40 g protein with some carbs now.", urgent: true))
                }
            }
            // Fuel on a training day.
            if hour >= 20 && eaten.calories < targets.calories * 0.7 {
                gaps.append(NutrientGap(nutrient: "Energy",
                                        why: "\(Int(eaten.calories)) of \(Int(targets.calories)) kcal on a training day. Under-fuelling slows recovery and growth.",
                                        fix: "Add a balanced meal before bed, for example rice, dal and curd."))
            }
        }

        // Fiber, when the estimates include it.
        let fiberItems = items.compactMap(\.fiber)
        if !fiberItems.isEmpty && hour >= 19 {
            let fiber = fiberItems.reduce(0, +)
            if fiber < 25 {
                gaps.append(NutrientGap(nutrient: "Fiber", why: "About \(Int(fiber)) g today; aim for 25 to 38 g.",
                                        fix: "Add vegetables, fruit, legumes or whole grains."))
            }
        }
        return gaps
    }
}

// MARK: - Nutritionist skill

enum NutritionChatStore {
    private static func key(_ day: Date) -> String {
        "nutrition.chat.\(Int(Calendar.current.startOfDay(for: day).timeIntervalSince1970))"
    }
    private static func planKey(_ day: Date) -> String {
        "nutrition.plan.\(Int(Calendar.current.startOfDay(for: day).timeIntervalSince1970))"
    }

    static func load(_ day: Date) -> [ChatTurn] {
        UserDefaults.standard.data(forKey: key(day)).flatMap { try? JSONDecoder().decode([ChatTurn].self, from: $0) } ?? []
    }
    static func save(_ turns: [ChatTurn], day: Date) {
        UserDefaults.standard.set(try? JSONEncoder().encode(turns), forKey: key(day))
    }
    static func plan(_ day: Date) -> String? { UserDefaults.standard.string(forKey: planKey(day)) }
    static func savePlan(_ text: String?, day: Date) { UserDefaults.standard.set(text, forKey: planKey(day)) }

    static let gapsKey = "nutrition.aiGaps"
}

extension CoachService {
    private func nutritionSystem() -> String {
        system("""
        Act as Koach's sports nutritionist. Tie every suggestion to the athlete's training: carbs around sessions, \
        protein spread over 4 or more meals at about 0.3 g per kg each, 1.6 to 2.2 g protein per kg a day, \
        a 250 to 500 kcal surplus to build muscle or a moderate deficit to lose fat as the goal says. \
        Respect diet, allergies and the foods they mention. Prefer simple, local, affordable foods. \
        Give grams and macros per meal. Never give medical advice.
        """)
    }

    func nutritionContext(day: Date, food: [FoodEntry], session: WorkoutSession?, readiness: DailyReadiness?) -> String {
        let p = ProfileStore.load()
        let training = session != nil && session?.status != .skipped
        let t = DayTargets.make(p, training: training).macros
        let items = food.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
        let eaten = items.map { "\($0.date.formatted(date: .omitted, time: .shortened)) \($0.meal.label): \($0.name), \(Int($0.calories)) kcal, P\(Int($0.protein)) C\(Int($0.carbs)) F\(Int($0.fat))" }
        let trainingLine: String = {
            guard let s = session, training else { return "Rest day." }
            var line = "\(s.title) (\(s.focus)) at \(s.date.formatted(date: .omitted, time: .shortened)), \(s.status.label.lowercased())"
            if let kcal = s.activeCalories { line += ", burned about \(Int(kcal)) kcal" }
            return line + "."
        }()
        return """
        Date: \(day.formatted(date: .complete, time: .omitted)). Now: \(Date.now.formatted(date: .omitted, time: .shortened)).
        Training today: \(trainingLine)
        Readiness: \(readiness?.promptLine ?? "not scored")
        Targets today (\(training ? "training day" : "rest day, carbs lower")): \(Int(t.calories)) kcal, \(Int(t.protein)) g protein, \(Int(t.carbs)) g carbs, \(Int(t.fat)) g fat.
        Eaten so far:
        \(eaten.isEmpty ? "nothing logged" : eaten.joined(separator: "\n"))
        """
    }

    /// One turn of the nutritionist chat. The first message usually asks for today's meal plan.
    func nutritionChat(history: [ChatTurn], message: String, context: String) async throws -> String {
        var messages = [AIMessage(role: .user, text: context + "\n\nKeep replies short and practical, plain text with simple bullets.")]
        messages.append(AIMessage(role: .assistant, text: "Got it. What would you like to plan?"))
        for turn in history { messages.append(AIMessage(role: turn.fromCoach ? .assistant : .user, text: turn.text)) }
        messages.append(AIMessage(role: .user, text: message))
        return try await provider.complete(system: nutritionSystem(), messages: messages, json: false)
    }

    struct GapsDTO: Codable { var gaps: [NutrientGap] }

    /// Looks for nutrient gaps over the last week, including micronutrients, in light of training.
    func nutrientGaps(food: [FoodEntry], sessions: [WorkoutSession]) async throws -> [NutrientGap] {
        let lines = food.map { "\($0.date.formatted(date: .abbreviated, time: .shortened)) \($0.meal.label): \($0.name), \(Int($0.calories)) kcal, P\(Int($0.protein)) C\(Int($0.carbs)) F\(Int($0.fat))" + ($0.fiber.map { " fiber \(Int($0))" } ?? "") }
        let training = sessions.filter { $0.status == .completed }.map { "\($0.date.formatted(date: .abbreviated, time: .omitted)): \($0.title)" + ($0.activeCalories.map { ", \(Int($0)) kcal" } ?? "") }
        let prompt = """
        Food log, last 7 days:
        \(lines.isEmpty ? "nothing logged" : lines.joined(separator: "\n"))
        Training, last 7 days:
        \(training.isEmpty ? "none" : training.joined(separator: "\n"))
        Find up to 5 nutrient gaps that matter for this athlete's training and goal: protein amount and timing, \
        carbs around sessions, energy balance, and likely micronutrient shortfalls from the foods eaten \
        (for example iron, calcium, vitamin D, B12, omega-3, magnesium, potassium, fiber). For each give the \
        nutrient, why it matters for their training (one sentence, cite what you saw in the log), and a concrete food fix. \
        Set "urgent" true only for gaps likely to hurt training this week.
        Return JSON: {"gaps": [{"nutrient": "Iron", "why": "...", "fix": "...", "urgent": false}]}
        """
        let reply = try await provider.complete(system: nutritionSystem(), messages: [AIMessage(role: .user, text: prompt)], json: true)
        return try Self.decode(GapsDTO.self, from: reply).gaps
    }
}
