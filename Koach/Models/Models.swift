import Foundation
import SwiftData

// MARK: - Workout

enum SessionStatus: String, Codable, CaseIterable {
    case planned, locked, inProgress, completed, skipped

    var label: String {
        switch self {
        case .planned: "Draft"
        case .locked: "Scheduled"
        case .inProgress: "In progress"
        case .completed: "Done"
        case .skipped: "Skipped"
        }
    }
}

@Model
final class WorkoutSession {
    var date: Date
    var title: String
    var focus: String
    var statusRaw: String
    var coachNote: String
    var warmup: String
    var skipReason: String?
    var startedAt: Date?
    var finishedAt: Date?
    var summary: String?
    var stretchesData: Data?
    /// Hard constraints the session review hands to the next plan (e.g. "hold bench at 80 kg").
    var carryForwardData: Data?
    /// The refine-with-coach conversation for this draft.
    var chatData: Data?
    /// Muscles the summary highlights (raw values of `Muscle`).
    var musclesWorkedData: Data?
    /// From Apple Health when a watch or band recorded the session.
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    var activeCalories: Double?
    var savedToHealth: Bool = false
    /// Discipline: when the session was created, and how its alarm was handled.
    var createdAt: Date?
    var alarmID: String?
    var alarmAccepted: Bool = false
    var snoozeCount: Int = 0
    var postponeCount: Int = 0
    @Relationship(deleteRule: .cascade, inverse: \ExerciseEntry.session)
    var exercises: [ExerciseEntry] = []

    init(date: Date, title: String, focus: String, coachNote: String = "", warmup: String = "") {
        self.date = date
        self.title = title
        self.focus = focus
        self.statusRaw = SessionStatus.planned.rawValue
        self.createdAt = .now
        self.coachNote = coachNote
        self.warmup = warmup
    }

    var status: SessionStatus {
        get { SessionStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var orderedExercises: [ExerciseEntry] { exercises.sorted { $0.order < $1.order } }
    var allSets: [SetEntry] { orderedExercises.flatMap(\.orderedSets) }
    var doneSets: Int { allSets.filter(\.done).count }
    var totalSets: Int { allSets.count }
    var progress: Double { totalSets == 0 ? 0 : Double(doneSets) / Double(totalSets) }
    var volume: Double { allSets.filter(\.done).reduce(0) { $0 + $1.weight * Double($1.reps) } }

    var carryForward: [String] {
        get { carryForwardData.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
        set { carryForwardData = try? JSONEncoder().encode(newValue) }
    }

    var chat: [ChatTurn] {
        get { chatData.flatMap { try? JSONDecoder().decode([ChatTurn].self, from: $0) } ?? [] }
        set { chatData = try? JSONEncoder().encode(newValue) }
    }

    var workingSetsDone: Int { allSets.filter { $0.done && !$0.isWarmup }.count }

    var stretches: [StretchItem] {
        get { stretchesData.flatMap { try? JSONDecoder().decode([StretchItem].self, from: $0) } ?? [] }
        set { stretchesData = try? JSONEncoder().encode(newValue) }
    }
}

@Model
final class ExerciseEntry {
    var order: Int
    var name: String
    var catalogID: String?
    var muscle: String
    var supersetGroup: String?
    var tempo: String
    var targetReps: String
    var targetWeight: Double
    var restSeconds: Int
    var technique: String
    var cues: String
    var safety: String
    var session: WorkoutSession?
    @Relationship(deleteRule: .cascade, inverse: \SetEntry.exercise)
    var sets: [SetEntry] = []

    init(order: Int, name: String, muscle: String, supersetGroup: String? = nil, tempo: String = "3-1-1-0",
         targetReps: String = "8-10", targetWeight: Double = 0, restSeconds: Int = 90,
         technique: String = "", cues: String = "", safety: String = "") {
        self.order = order
        self.name = name
        self.muscle = muscle
        self.supersetGroup = supersetGroup
        self.tempo = tempo
        self.targetReps = targetReps
        self.targetWeight = targetWeight
        self.restSeconds = restSeconds
        self.technique = technique
        self.cues = cues
        self.safety = safety
    }

    var orderedSets: [SetEntry] { sets.sorted { $0.index < $1.index } }
    var warmupSets: [SetEntry] { orderedSets.filter(\.isWarmup) }
    var workingSets: [SetEntry] { orderedSets.filter { !$0.isWarmup } }
    var isDone: Bool { !sets.isEmpty && sets.allSatisfy(\.done) }
}

@Model
final class SetEntry {
    var index: Int
    var weight: Double
    var reps: Int
    var rir: Int?
    var toFailure: Bool
    var isWarmup: Bool
    var done: Bool
    var completedAt: Date?
    /// What the plan suggested, so the planner can see when the user overrode it.
    var plannedWeight: Double?
    var plannedReps: Int?
    var restSeconds: Int?
    var exercise: ExerciseEntry?

    init(index: Int, weight: Double, reps: Int, toFailure: Bool = false, isWarmup: Bool = false) {
        self.index = index
        self.weight = weight
        self.reps = reps
        self.toFailure = toFailure
        self.isWarmup = isWarmup
        self.done = false
        self.plannedWeight = weight
        self.plannedReps = reps
    }

    /// True when the user changed the suggested weight or reps before completing the set.
    var wasOverridden: Bool {
        guard done else { return false }
        return (plannedWeight.map { abs($0 - weight) > 0.01 } ?? false) || (plannedReps.map { $0 != reps } ?? false)
    }

    /// Epley estimate of one-rep max.
    var estimated1RM: Double { reps <= 1 ? weight : weight * (1 + Double(reps) / 30) }
}

// MARK: - Body and food

@Model
final class BodyCheckIn {
    var date: Date
    var bodyweight: Double?
    var sleepHours: Double
    var soreness: Int
    var energy: Int
    var notes: String
    @Attribute(.externalStorage) var photo: Data?
    var aiFeedback: String?

    init(date: Date = .now, bodyweight: Double? = nil, sleepHours: Double = 7, soreness: Int = 2,
         energy: Int = 3, notes: String = "", photo: Data? = nil) {
        self.date = date
        self.bodyweight = bodyweight
        self.sleepHours = sleepHours
        self.soreness = soreness
        self.energy = energy
        self.notes = notes
        self.photo = photo
    }
}

enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack, preWorkout, postWorkout
    var id: String { rawValue }
    var label: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snack: "Snack"
        case .preWorkout: "Pre-workout"
        case .postWorkout: "Post-workout"
        }
    }
}

@Model
final class FoodEntry {
    var date: Date
    var name: String
    var mealRaw: String
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?
    @Attribute(.externalStorage) var photo: Data?
    var aiNote: String?
    /// Tag of the copy saved in Apple Health, so edits and deletes stay in sync.
    var healthID: String?

    init(date: Date = .now, name: String, meal: MealType, calories: Double, protein: Double,
         carbs: Double, fat: Double, photo: Data? = nil, aiNote: String? = nil) {
        self.date = date
        self.name = name
        self.mealRaw = meal.rawValue
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.photo = photo
        self.aiNote = aiNote
    }

    var meal: MealType { MealType(rawValue: mealRaw) ?? .snack }
}

// MARK: - Value types

struct StretchItem: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var target: String
    var seconds: Int
    var steps: [String]
    var postureCues: [String]
    var symbol: String?
}

struct Macros: Codable, Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    static let zero = Macros(calories: 0, protein: 0, carbs: 0, fat: 0)
}

enum Goal: String, Codable, CaseIterable, Identifiable {
    case buildMuscle, strength, leanBulk, recomp, cut, endurance, athletic, generalFitness, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .buildMuscle: "Build muscle"
        case .strength: "Get stronger"
        case .leanBulk: "Lean bulk"
        case .recomp: "Lose fat and build muscle"
        case .cut: "Lose fat"
        case .endurance: "Stamina and conditioning"
        case .athletic: "Sport performance"
        case .generalFitness: "General fitness and health"
        case .other: "Other"
        }
    }
    var calorieAdjust: Double {
        switch self {
        case .leanBulk, .buildMuscle: 250
        case .cut: -450
        case .recomp: -150
        default: 0
        }
    }
}

enum Experience: String, Codable, CaseIterable, Identifiable {
    case beginner, intermediate, advanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .beginner: "Beginner (under 1 year)"
        case .intermediate: "Intermediate (1 to 3 years)"
        case .advanced: "Advanced (3+ years)"
        }
    }
}

/// Preset training splits. The split is a guideline the user can change at any time.
enum SplitPreset: String, CaseIterable, Identifiable {
    case pplCore, ppl, upperLower, fullBody, bro, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .pplCore: "Push, pull, legs + core and extras"
        case .ppl: "Push, pull, legs"
        case .upperLower: "Upper / lower"
        case .fullBody: "Full body"
        case .bro: "One muscle group a day"
        case .custom: "Custom"
        }
    }
    var days: [String] {
        switch self {
        case .pplCore: ["Push", "Pull", "Legs", "Core & Extras"]
        case .ppl: ["Push", "Pull", "Legs"]
        case .upperLower: ["Upper", "Lower"]
        case .fullBody: ["Full body"]
        case .bro: ["Chest", "Back", "Legs", "Shoulders", "Arms"]
        case .custom: []
        }
    }
    static func matching(_ split: [String]) -> SplitPreset {
        allCases.first { $0 != .custom && $0.days == split } ?? .custom
    }
}

struct ChatTurn: Codable, Hashable {
    var fromCoach: Bool
    var text: String
}

enum WeightUnit: String, Codable, CaseIterable, Identifiable {
    case kg, lb
    var id: String { rawValue }
}

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable {
    case desk, light, active, veryActive
    var id: String { rawValue }
    var label: String {
        switch self {
        case .desk: "Desk job"
        case .light: "Lightly active"
        case .active: "On my feet a lot"
        case .veryActive: "Physical job"
        }
    }
    /// Multiplier on BMR, including about 4-5 lifting sessions a week.
    var factor: Double {
        switch self {
        case .desk: 1.45
        case .light: 1.55
        case .active: 1.7
        case .veryActive: 1.85
        }
    }
}

/// Everything a coach would know about the athlete. Stored as JSON; new fields fall back to defaults.
struct UserProfile: Codable, Equatable {
    // About you
    var name = ""
    var sex: Sex = .male
    var birthYear: Int = 1995
    var heightCm: Double = 175
    var bodyweight: Double = 75
    var bodyFatPercent: Double? = nil
    var unit: WeightUnit = .kg
    var occupation = ""
    var activity: ActivityLevel = .light

    // Goals
    var goal: Goal = .buildMuscle
    var goalOther = ""
    var secondaryGoals: [Goal] = []
    var experience: Experience = .intermediate
    var targetWeight: Double? = nil
    var targetDate: Date? = nil
    var goalNotes = "Keep building muscle and strength after two years with a coach."

    // Training background
    var trainingYears: Double = 2
    var split: [String] = SplitPreset.pplCore.days
    var blockLengthWeeks: Int = 4           // building weeks + 1 deload week
    var blockStart: Date = Calendar.current.startOfDay(for: .now)
    var laggingMuscles: [String] = []        // raw values of Muscle, from body reviews or the user
    var trainingDays: [Int] = [2, 3, 4, 6, 7] // Calendar weekday numbers, 1 = Sunday
    var sessionHour: Int = 18
    var sessionMinute: Int = 0
    var sessionLengthMinutes: Int = 75
    var style = "Hypertrophy and strength. Controlled eccentrics (3 s down), occasional sets to failure, supersets, open to research-backed experiments."
    var equipment = "Full commercial gym"
    var favoriteExercises = ""
    var avoidExercises = ""
    var currentLifts = "" // e.g. "Bench 90x5, Squat 120x5, Deadlift 150x5"

    // Health
    var injuries = ""
    var medicalNotes = ""
    var sleepTargetHours: Double = 8
    var stressLevel: Int = 3 // 1-5

    // Nutrition
    var diet = "No restrictions"
    var allergies = ""
    var supplements = ""
    var mealsPerDay: Int = 4
    var waterTargetLiters: Double = 3.5
    var calorieTarget: Double = 2600
    var proteinTarget: Double = 160
    var carbTarget: Double = 300
    var fatTarget: Double = 75

    // Regular checks
    var checkInHour: Int = 8           // daily body check-in reminder
    var measureWeekday: Int = 1        // weekly measurements, 1 = Sunday
    var photoDayOfMonth: Int = 1       // monthly progress photos

    // What the coach has learned (the AI keeps this up to date; you can edit it)
    var coachNotes = ""
    /// Next week's focus, set in the Sunday check-in with the coach.
    var weeklyFocus = ""

    var age: Int { max(14, Calendar.current.component(.year, from: .now) - birthYear) }
    var goalText: String { goal == .other && !goalOther.isEmpty ? goalOther : goal.label }

    /// 1-based week inside the current training block; the last week is the deload.
    var blockWeek: Int {
        let days = Calendar.current.dateComponents([.day], from: blockStart, to: .now).day ?? 0
        return (max(0, days) / 7) % max(blockLengthWeeks, 2) + 1
    }
    var isDeloadWeek: Bool { blockWeek == max(blockLengthWeeks, 2) }
    var lagging: Set<Muscle> { Set(laggingMuscles.compactMap(Muscle.init(rawValue:))) }

    var targets: Macros { Macros(calories: calorieTarget, protein: proteinTarget, carbs: carbTarget, fat: fatTarget) }
    var bodyweightKg: Double { unit == .kg ? bodyweight : bodyweight * 0.4536 }

    mutating func recomputeTargets() {
        // Katch-McArdle when body fat is known, otherwise Mifflin-St Jeor.
        let bmr: Double
        if let bf = bodyFatPercent, bf > 3, bf < 60 {
            bmr = 370 + 21.6 * bodyweightKg * (1 - bf / 100)
        } else {
            let sexAdjust: Double = switch sex {
            case .male: 5
            case .female: -161
            case .other: -78
            }
            bmr = 10 * bodyweightKg + 6.25 * heightCm - 5 * Double(age) + sexAdjust
        }
        let tdee = bmr * activity.factor
        let adjust = goal.calorieAdjust
        calorieTarget = (tdee + adjust).rounded()
        proteinTarget = (bodyweightKg * 2.0).rounded()
        fatTarget = (bodyweightKg * 0.9).rounded()
        carbTarget = max(0, ((calorieTarget - proteinTarget * 4 - fatTarget * 9) / 4).rounded())
    }
}

enum ProfileStore {
    private static let key = "userProfile"

    static func load() -> UserProfile {
        guard let data = UserDefaults.standard.data(forKey: key) else { return UserProfile() }
        if let p = try? JSONDecoder().decode(UserProfile.self, from: data) { return p }
        // Older saves may miss newer fields: overlay what was saved on top of the defaults.
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaultsData = try? JSONEncoder().encode(UserProfile()),
              var merged = try? JSONSerialization.jsonObject(with: defaultsData) as? [String: Any]
        else { return UserProfile() }
        merged.merge(saved) { _, new in new }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              let p = try? JSONDecoder().decode(UserProfile.self, from: mergedData) else { return UserProfile() }
        return p
    }

    static func save(_ p: UserProfile) {
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: key) }
    }
}

// MARK: - Weekly body measurements and progress photos

@Model
final class BodyMeasurement {
    var date: Date
    var bodyweight: Double?
    var bodyFatPercent: Double?
    var waistCm: Double?
    var chestCm: Double?
    var armCm: Double?
    var thighCm: Double?
    var hipsCm: Double?
    var neckCm: Double?
    var restingHR: Int?
    var notes: String
    @Attribute(.externalStorage) var frontPhoto: Data?
    @Attribute(.externalStorage) var sidePhoto: Data?
    @Attribute(.externalStorage) var backPhoto: Data?
    var aiAssessment: String?
    /// Muscles the body review suggests bringing up (raw values of Muscle), until the athlete applies them.
    var suggestedLaggingData: Data?

    var suggestedLagging: [Muscle] {
        get { suggestedLaggingData.flatMap { try? JSONDecoder().decode([String].self, from: $0) }?.compactMap(Muscle.init(rawValue:)) ?? [] }
        set { suggestedLaggingData = try? JSONEncoder().encode(newValue.map(\.rawValue)) }
    }

    init(date: Date = .now, notes: String = "") {
        self.date = date
        self.notes = notes
    }

    var hasPhotos: Bool { frontPhoto != nil || sidePhoto != nil || backPhoto != nil }

    /// Compact text for the AI coach.
    var summary: String {
        var parts: [String] = []
        if let v = bodyweight { parts.append("weight \(v.clean)") }
        if let v = bodyFatPercent { parts.append("body fat \(v.clean)%") }
        if let v = waistCm { parts.append("waist \(v.clean) cm") }
        if let v = chestCm { parts.append("chest \(v.clean) cm") }
        if let v = armCm { parts.append("arm \(v.clean) cm") }
        if let v = thighCm { parts.append("thigh \(v.clean) cm") }
        if let v = hipsCm { parts.append("hips \(v.clean) cm") }
        if let v = neckCm { parts.append("neck \(v.clean) cm") }
        if let v = restingHR { parts.append("resting HR \(v)") }
        if !notes.isEmpty { parts.append("notes: \(notes)") }
        return "\(date.formatted(date: .abbreviated, time: .omitted)): " + (parts.isEmpty ? "photos only" : parts.joined(separator: ", "))
    }
}
