import Foundation

/// What the iPhone sends the Watch about the session on the gym floor, and what comes back.
/// Compiled into both the iPhone app and the Watch app.
struct WatchWorkout: Codable, Equatable {
    struct Set: Codable, Equatable, Identifiable {
        /// "<exercise order>-<set index>", stable for the session.
        var id: String
        var label: String          // "Warm-up", "Set 2"
        var reps: Int
        var weight: Double
        var toFailure: Bool
        var isWarmup: Bool
        var done: Bool
        var restSeconds: Int
    }
    struct Exercise: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var tempo: String
        var superset: String?
        var sets: [Set]
    }

    var key: String                // session start time, so stale messages are ignored
    var title: String
    var status: String             // locked, inProgress, completed
    var unit: String               // kg or lb
    var exercises: [Exercise]

    var allSets: [Set] { exercises.flatMap(\.sets) }
    var current: (exercise: Exercise, set: Set)? {
        for e in exercises { if let s = e.sets.first(where: { !$0.done }) { return (e, s) } }
        return nil
    }
    var setsDone: Int { allSets.filter(\.done).count }
}

enum WatchMessage {
    static let workout = "workout"     // phone → watch: encoded WatchWorkout, or empty Data for none
    static let action = "action"       // watch → phone: "start", "done" or "undo"
    static let key = "key"
    static let setID = "set"
    static let reps = "reps"
    static let weight = "weight"
}
