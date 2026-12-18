import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The short card two friends swap in person. No server: it travels phone to phone and is stored locally.
struct FriendCard: Codable, Hashable {
    struct RecentSession: Codable, Hashable {
        var date: Date
        var title: String
        var sets: Int
        var minutes: Int?
        var calories: Int?
    }

    struct RoutineExercise: Codable, Hashable {
        var name: String
        var exerciseId: String?
        var muscle: String
        var supersetGroup: String?
        var sets: Int
        var targetReps: String
        var tempo: String
        var restSeconds: Int
        var weight: Double?
    }

    struct Routine: Codable, Hashable {
        var title: String
        var focus: String
        var warmup: String
        var exercises: [RoutineExercise]
    }

    var version = 1
    var id: String
    var name: String
    var score: Int
    var rank: String
    var badges: [String]
    var cleanStreak: Int
    var weekStreak: Int
    var sessions30: Int
    var recent: [RecentSession]?
    var caloriesBurned7d: Int?
    var caloriesEatenAvg7d: Int?
    var routine: Routine?
    var unit: String
    var updatedAt: Date

    /// This phone's stable friend id, made once.
    static var myID: String {
        if let id = UserDefaults.standard.string(forKey: "peers.myID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "peers.myID")
        return id
    }

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return try e.encode(self)
    }

    static func decode(_ data: Data) throws -> FriendCard {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(FriendCard.self, from: data)
    }
}

/// What the user lets their card include.
enum CardPrivacy {
    static let historyKey = "peers.shareHistory", caloriesKey = "peers.shareCalories"
    static let routineKey = "peers.shareRoutine", weightsKey = "peers.shareWeights"

    private static func flag(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
    static var history: Bool { flag(historyKey, true) }
    static var calories: Bool { flag(caloriesKey, true) }
    static var routine: Bool { flag(routineKey, true) }
    static var weights: Bool { flag(weightsKey, false) }
}

enum FriendCardBuilder {
    @MainActor
    static func make(sessions: [WorkoutSession], food: [FoodEntry], profile: UserProfile, now: Date = .now) -> FriendCard {
        let report = DisciplineEngine.compute(sessions: sessions, profile: profile, now: now)
        let done = sessions.filter { $0.status == .completed }.sorted { $0.date > $1.date }
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let weekAgo = now.addingTimeInterval(-7 * 86_400)

        var card = FriendCard(id: FriendCard.myID,
                              name: profile.name.isEmpty ? "Koach athlete" : profile.name,
                              score: report.score, rank: report.rank.name,
                              badges: report.earnedBadges.filter { !$0.isRank }.map(\.name),
                              cleanStreak: report.cleanStreak, weekStreak: Stats.weekStreak(sessions),
                              sessions30: done.filter { $0.date > monthAgo }.count,
                              unit: profile.unit.rawValue, updatedAt: now)
        if CardPrivacy.history {
            card.recent = done.prefix(6).map { s in
                FriendCard.RecentSession(date: s.date, title: s.title, sets: s.workingSetsDone,
                                         minutes: s.startedAt.flatMap { st in s.finishedAt.map { Int($0.timeIntervalSince(st) / 60) } },
                                         calories: s.activeCalories.map { Int($0) })
            }
        }
        if CardPrivacy.calories {
            let week = done.filter { $0.date > weekAgo }
            let burned = week.reduce(0.0) { total, s in
                if let kcal = s.activeCalories { return total + kcal }
                guard let st = s.startedAt, let fin = s.finishedAt else { return total }
                return total + HealthService.estimatedCalories(minutes: fin.timeIntervalSince(st) / 60, bodyweightKg: profile.bodyweightKg)
            }
            card.caloriesBurned7d = Int(burned)
            let eaten = food.filter { $0.date > weekAgo }
            let days = Set(eaten.map { Calendar.current.startOfDay(for: $0.date) }).count
            if days > 0 { card.caloriesEatenAvg7d = Int(eaten.reduce(0) { $0 + $1.calories } / Double(days)) }
        }
        if CardPrivacy.routine, let last = done.first {
            card.routine = FriendCard.Routine(
                title: last.title, focus: last.focus, warmup: last.warmup,
                exercises: last.orderedExercises.map { e in
                    FriendCard.RoutineExercise(name: e.name, exerciseId: e.catalogID, muscle: e.muscle,
                                               supersetGroup: e.supersetGroup, sets: max(1, e.workingSets.count),
                                               targetReps: e.targetReps, tempo: e.tempo, restSeconds: e.restSeconds,
                                               weight: CardPrivacy.weights ? e.targetWeight : nil)
                })
        }
        return card
    }
}

// MARK: - Stored friends

@Model
final class Friend {
    @Attribute(.unique) var friendID: String
    var name: String
    var cardData: Data
    var addedAt: Date
    var updatedAt: Date

    init(card: FriendCard, data: Data) {
        friendID = card.id
        name = card.name
        cardData = data
        addedAt = .now
        updatedAt = .now
    }

    var card: FriendCard? { try? FriendCard.decode(cardData) }
}

enum FriendStore {
    /// Adds a new friend or refreshes an existing one. Returns the friend's name.
    @MainActor
    @discardableResult
    static func upsert(_ data: Data, in context: ModelContext) throws -> String {
        let card = try FriendCard.decode(data)
        guard card.id != FriendCard.myID else { return card.name }
        let id = card.id
        let existing = try context.fetch(FetchDescriptor<Friend>(predicate: #Predicate { $0.friendID == id })).first
        if let existing {
            existing.name = card.name
            existing.cardData = data
            existing.updatedAt = .now
        } else {
            context.insert(Friend(card: card, data: data))
        }
        return card.name
    }

    /// Imports a card file opened from AirDrop, Files or Messages.
    @MainActor
    static func importFile(_ url: URL, into context: ModelContext) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? upsert(data, in: context)
    }
}

// MARK: - AirDrop file

extension UTType {
    static let koachCard = UTType(exportedAs: "app.koach.friendcard")
}

struct FriendCardFile: Transferable {
    var card: FriendCard

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .koachCard) { file in try file.card.encoded() }
            .suggestedFileName("Koach friend card.koachcard")
    }
}

extension FriendCard.Routine {
    /// Turns a friend's routine into a plan the athlete can schedule.
    func asPlan(from friend: String) -> PlanDTO {
        PlanDTO(title: title, focus: focus,
                rationale: "Copied from \(friend)'s routine. Weights are a starting point: adjust them to your own lifts.",
                warmup: warmup,
                exercises: exercises.map { e in
                    PlanDTO.Exercise(exerciseId: e.exerciseId, name: e.name, muscle: e.muscle, supersetGroup: e.supersetGroup,
                                     warmupSets: nil, sets: e.sets, targetReps: e.targetReps, targetWeight: e.weight ?? 0,
                                     tempo: e.tempo, restSeconds: e.restSeconds, technique: nil, lastSetToFailure: nil,
                                     loadReason: nil, cues: "", safety: "")
                },
                stretches: [], motivation: nil, coachMessage: nil, estimatedMinutes: nil)
    }
}
