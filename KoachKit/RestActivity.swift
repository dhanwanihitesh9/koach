import Foundation
import ActivityKit

/// The rest timer shown on the Lock Screen and in the Dynamic Island between sets.
/// Shared by the app (which starts it) and the widget extension (which draws it).
struct RestActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date
        var startedAt: Date
        /// What comes after the rest, e.g. "Bench press, set 2 · 8 × 60 kg".
        var nextUp: String
        var setsDone: Int
        var setsTotal: Int
    }

    var sessionTitle: String
}
