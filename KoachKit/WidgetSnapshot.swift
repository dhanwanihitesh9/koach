import Foundation

/// A small summary of the user's day that the app writes and the widgets read.
/// It lives in the shared App Group so the widget extension can see it.
struct WidgetSnapshot: Codable, Equatable {
    struct Session: Codable, Equatable {
        var title: String
        var focus: String
        var date: Date
        /// planned, locked, inProgress, completed or skipped.
        var status: String
        var exercises: [String]
        var setsDone: Int
        var setsTotal: Int
    }

    var next: Session?
    var disciplineScore: Int
    var rank: String
    var rankSymbol: String
    var nextRank: String?
    var pointsToNextRank: Int?
    /// 0...1, how far the score is from the current rank's floor to the next rank.
    var rankProgress: Double
    var weekStreak: Int
    var caloriesEaten: Double
    var calorieTarget: Double
    var proteinEaten: Double
    var proteinTarget: Double
    var updated: Date

    static let placeholder = WidgetSnapshot(
        next: Session(title: "Push day", focus: "Chest, shoulders, triceps",
                      date: Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now,
                      status: "locked", exercises: ["Bench press", "Overhead press", "Incline dumbbell press", "Lateral raise"],
                      setsDone: 0, setsTotal: 16),
        disciplineScore: 120, rank: "Committed", rankSymbol: "flame.fill", nextRank: "Relentless", pointsToNextRank: 30, rankProgress: 0.6,
        weekStreak: 3, caloriesEaten: 1450, calorieTarget: 2600, proteinEaten: 95, proteinTarget: 160, updated: .now)
}

enum WidgetStore {
    /// The App Group shared by Koach and its widgets. Set in both entitlements files.
    static var groupID: String {
        let bundle = Bundle.main.bundleIdentifier ?? "app.koach.ios"
        let app = bundle.hasSuffix(".widgets") ? String(bundle.dropLast(".widgets".count)) : bundle
        return "group." + app
    }
    static let key = "widget.snapshot"
    static let widgetKind = "KoachToday"
    static let disciplineKind = "KoachDiscipline"

    static var defaults: UserDefaults? { UserDefaults(suiteName: groupID) }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns true when the stored snapshot changed.
    @discardableResult
    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        var compare = snapshot
        if let old = load() {
            compare.updated = old.updated
            if compare == old { return false }
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults?.set(data, forKey: key)
        return true
    }
}
