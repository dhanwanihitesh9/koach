import Foundation
import SwiftData

/// Sample week so App Review (or a curious new user) can see Koach working without an AI key.
enum DemoData {
    static let flagKey = "demo.loaded"

    @MainActor
    static func load(into context: ModelContext) {
        let cal = Calendar.current
        let profile = ProfileStore.load()
        let today = cal.startOfDay(for: .now)
        let split = profile.split.isEmpty ? SplitPreset.ppl.days : profile.split
        var history: [WorkoutSession] = []
        for (n, offset) in [-8, -6, -5, -3, -1].enumerated() {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let start = cal.date(bySettingHour: profile.sessionHour, minute: profile.sessionMinute, second: 0, of: day) else { continue }
            let plan = Library.offlinePlan(focus: split[n % split.count], history: history)
            let s = plan.makeSession(on: start, in: context)
            s.createdAt = start.addingTimeInterval(-86_400)
            s.status = .completed
            s.startedAt = start.addingTimeInterval(5 * 60)
            s.finishedAt = start.addingTimeInterval(70 * 60)
            for set in s.allSets {
                set.done = true
                set.completedAt = s.finishedAt
            }
            s.summary = "Sample session. Solid effort with steady loads; next time add a rep on the first two exercises."
            history.insert(s, at: 0)
        }
        let foods: [(String, MealType, Double, Double, Double, Double, Int)] = [
            ("Oats with whey and banana", .breakfast, 520, 38, 78, 9, 8),
            ("Chicken rice bowl", .lunch, 690, 48, 82, 16, 13),
            ("Greek yogurt and berries", .snack, 220, 20, 26, 4, 16),
        ]
        for f in foods {
            let date = cal.date(bySettingHour: f.6, minute: 0, second: 0, of: today) ?? today
            let entry = FoodEntry(date: min(date, .now), name: f.0, meal: f.1, calories: f.2, protein: f.3, carbs: f.4, fat: f.5)
            entry.fiber = 6
            context.insert(entry)
        }
        context.insert(BodyCheckIn(date: .now, sleepHours: 7.5, soreness: 2, energy: 4, notes: "Sample check-in"))
        UserDefaults.standard.set(true, forKey: flagKey)
    }
}
