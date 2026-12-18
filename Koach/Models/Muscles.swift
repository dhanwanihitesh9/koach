import Foundation

/// The muscle regions Koach tracks. Used for weekly volume, readiness, the anatomy view and the planner's context.
enum Muscle: String, CaseIterable, Codable, Identifiable, Hashable {
    case chestUpper, chestMid, chestLower
    case deltsFront, deltsSide, deltsRear, rotatorCuff
    case biceps, brachialis, tricepsLong, tricepsLateralMedial, forearmFlexors, forearmExtensors
    case lats, trapsUpper, trapsMidLower, rhomboids, teresMajor, erectors
    case absRectus, obliques, transverseAbdominis, hipFlexors
    case gluteMax, gluteMedMin, adductors, abductorsTfl
    case quads, hamstrings, calvesGastrocnemius, calvesSoleus, tibialis
    case neck

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chestUpper: "Upper chest"
        case .chestMid: "Mid chest"
        case .chestLower: "Lower chest"
        case .deltsFront: "Front delts"
        case .deltsSide: "Side delts"
        case .deltsRear: "Rear delts"
        case .rotatorCuff: "Rotator cuff"
        case .biceps: "Biceps"
        case .brachialis: "Brachialis"
        case .tricepsLong: "Triceps (long head)"
        case .tricepsLateralMedial: "Triceps (outer heads)"
        case .forearmFlexors: "Forearm flexors"
        case .forearmExtensors: "Forearm extensors"
        case .lats: "Lats"
        case .trapsUpper: "Upper traps"
        case .trapsMidLower: "Mid and lower traps"
        case .rhomboids: "Rhomboids"
        case .teresMajor: "Teres major"
        case .erectors: "Lower back"
        case .absRectus: "Abs"
        case .obliques: "Obliques"
        case .transverseAbdominis: "Deep core"
        case .hipFlexors: "Hip flexors"
        case .gluteMax: "Glutes"
        case .gluteMedMin: "Side glutes"
        case .adductors: "Adductors"
        case .abductorsTfl: "Abductors"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .calvesGastrocnemius: "Calves"
        case .calvesSoleus: "Soleus"
        case .tibialis: "Shins"
        case .neck: "Neck"
        }
    }

    /// The anatomical muscles behind each training region.
    var anatomicalName: String {
        switch self {
        case .chestUpper: "Pectoralis major, clavicular head"
        case .chestMid: "Pectoralis major, sternal head"
        case .chestLower: "Pectoralis major, abdominal head"
        case .deltsFront: "Deltoid, anterior head"
        case .deltsSide: "Deltoid, lateral head"
        case .deltsRear: "Deltoid, posterior head"
        case .rotatorCuff: "Infraspinatus, teres minor, supraspinatus, subscapularis"
        case .biceps: "Biceps brachii, long and short heads"
        case .brachialis: "Brachialis"
        case .tricepsLong: "Triceps brachii, long head"
        case .tricepsLateralMedial: "Triceps brachii, lateral and medial heads"
        case .forearmFlexors: "Brachioradialis and wrist flexors"
        case .forearmExtensors: "Wrist and finger extensors"
        case .lats: "Latissimus dorsi"
        case .trapsUpper: "Trapezius, upper fibres"
        case .trapsMidLower: "Trapezius, middle and lower fibres"
        case .rhomboids: "Rhomboid major and minor"
        case .teresMajor: "Teres major"
        case .erectors: "Erector spinae"
        case .absRectus: "Rectus abdominis"
        case .obliques: "External and internal obliques"
        case .transverseAbdominis: "Transversus abdominis"
        case .hipFlexors: "Iliopsoas"
        case .gluteMax: "Gluteus maximus"
        case .gluteMedMin: "Gluteus medius and minimus"
        case .adductors: "Adductor longus, brevis, magnus and gracilis"
        case .abductorsTfl: "Tensor fasciae latae"
        case .quads: "Quadriceps: rectus femoris, vastus lateralis, medialis, intermedius"
        case .hamstrings: "Hamstrings: biceps femoris, semitendinosus, semimembranosus"
        case .calvesGastrocnemius: "Gastrocnemius, medial and lateral heads"
        case .calvesSoleus: "Soleus"
        case .tibialis: "Tibialis anterior"
        case .neck: "Sternocleidomastoid and deep neck flexors"
        }
    }

    enum Group: String, CaseIterable, Identifiable {
        case chest = "Chest", shoulders = "Shoulders", arms = "Arms", back = "Back"
        case core = "Core", hips = "Hips", legs = "Legs", neck = "Neck"
        var id: String { rawValue }
    }

    var group: Group {
        switch self {
        case .chestUpper, .chestMid, .chestLower: .chest
        case .deltsFront, .deltsSide, .deltsRear, .rotatorCuff: .shoulders
        case .biceps, .brachialis, .tricepsLong, .tricepsLateralMedial, .forearmFlexors, .forearmExtensors: .arms
        case .lats, .trapsUpper, .trapsMidLower, .rhomboids, .teresMajor, .erectors: .back
        case .absRectus, .obliques, .transverseAbdominis, .hipFlexors: .core
        case .gluteMax, .gluteMedMin, .adductors, .abductorsTfl: .hips
        case .quads, .hamstrings, .calvesGastrocnemius, .calvesSoleus, .tibialis: .legs
        case .neck: .neck
        }
    }

    /// Small stabiliser-type regions get a lower weekly target than the big movers.
    var weeklyTarget: ClosedRange<Double> {
        switch self {
        case .rotatorCuff, .brachialis, .forearmFlexors, .forearmExtensors, .teresMajor, .transverseAbdominis,
             .hipFlexors, .abductorsTfl, .calvesSoleus, .tibialis, .neck, .erectors:
            4...10
        default:
            10...20
        }
    }

    /// Regions shown in the volume list (the tiny ones still count but are folded out of the main list).
    static let headline: [Muscle] = [
        .chestUpper, .chestMid, .deltsFront, .deltsSide, .deltsRear, .biceps, .tricepsLong, .tricepsLateralMedial,
        .lats, .trapsUpper, .trapsMidLower, .erectors, .absRectus, .obliques, .gluteMax, .quads, .hamstrings,
        .calvesGastrocnemius, .adductors,
    ]
}

struct CatalogExercise: Identifiable, Hashable {
    var id: String
    var name: String
    var category: String
    var equipment: String
    var primary: [Muscle]
    var secondary: [Muscle]

    /// Set credit per muscle: 1.0 primary, 0.5 secondary.
    var credits: [Muscle: Double] {
        var c: [Muscle: Double] = [:]
        for m in secondary { c[m] = 0.5 }
        for m in primary { c[m] = 1.0 }
        return c
    }
}

enum ExerciseCatalog {
    static let byID: [String: CatalogExercise] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Compact list the planner is allowed to choose from.
    static var promptList: String {
        all.map { e in
            let p = e.primary.map(\.rawValue).joined(separator: ",")
            let s = e.secondary.map(\.rawValue).joined(separator: ",")
            return "\(e.id) | \(e.name) | \(e.equipment) | P:\(p)\(s.isEmpty ? "" : " S:\(s)")"
        }.joined(separator: "\n")
    }

    private static func tokens(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "a", "with", "and", "or", "on", "of", "to", "at", "deg", "one", "arm", "single"]
        let cleaned = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return Set(String(cleaned).split(separator: " ").map { word -> String in
            var w = String(word)
            if w.hasSuffix("es"), w.count > 4 { w.removeLast(2) } else if w.hasSuffix("s"), w.count > 3 { w.removeLast() }
            switch w {
            case "dumbbell", "db": return "db"
            case "barbell", "bb": return "bb"
            case "pulley", "cable": return "cable"
            case "pulldown", "pull-down": return "pulldown"
            default: return w
            }
        }.filter { !stop.contains($0) })
    }

    /// Finds the catalog entry for an id or a free-text exercise name (as the AI or the user writes it).
    static func match(id: String? = nil, name: String) -> CatalogExercise? {
        if let id, let e = byID[id] { return e }
        let key = name.lowercased()
        if let e = all.first(where: { $0.name.lowercased() == key }) { return e }
        let t = tokens(name)
        guard !t.isEmpty else { return nil }
        var best: (CatalogExercise, Double)?
        for e in all {
            let et = tokens(e.name).union(tokens(e.id.replacingOccurrences(of: "_", with: " ")))
            let overlap = Double(t.intersection(et).count)
            guard overlap > 0 else { continue }
            let score = overlap / Double(t.union(et).count)
            if score > (best?.1 ?? 0) { best = (e, score) }
        }
        return (best?.1 ?? 0) >= 0.34 ? best?.0 : nil
    }

    /// Muscle credits for a logged exercise, falling back to the free-text muscle label.
    static func credits(forName name: String, id: String?, muscleLabel: String) -> [Muscle: Double] {
        if let e = match(id: id, name: name) { return e.credits }
        let l = muscleLabel.lowercased()
        let guesses: [(String, [Muscle])] = [
            ("upper chest", [.chestUpper]), ("chest", [.chestMid]), ("rear delt", [.deltsRear]),
            ("side delt", [.deltsSide]), ("front delt", [.deltsFront]), ("shoulder", [.deltsFront, .deltsSide]),
            ("bicep", [.biceps]), ("tricep", [.tricepsLong, .tricepsLateralMedial]), ("forearm", [.forearmFlexors]),
            ("lat", [.lats]), ("upper back", [.rhomboids, .trapsMidLower]), ("back", [.lats, .rhomboids]),
            ("trap", [.trapsUpper]), ("abs", [.absRectus]), ("core", [.absRectus]), ("oblique", [.obliques]),
            ("glute", [.gluteMax]), ("quad", [.quads]), ("hamstring", [.hamstrings]), ("calf", [.calvesGastrocnemius]),
            ("calves", [.calvesGastrocnemius]), ("adductor", [.adductors]),
        ]
        for (k, ms) in guesses where l.contains(k) {
            return Dictionary(uniqueKeysWithValues: ms.map { ($0, 1.0) })
        }
        return [:]
    }
}

// MARK: - Weekly volume and readiness

enum Readiness: String {
    case fatigued, recovering, ready
    var label: String { rawValue.capitalized }
}

struct MuscleState: Identifiable {
    var muscle: Muscle
    var setsThisWeek: Double
    var setsLastWeek: Double
    var lastTrained: Date?
    var readiness: Readiness
    var id: Muscle { muscle }

    var status: String {
        let t = muscle.weeklyTarget
        if setsThisWeek < t.lowerBound { return "under" }
        if setsThisWeek > t.upperBound { return "over" }
        return "on target"
    }
}

enum MuscleStats {
    /// Effective working sets per muscle over a date window (completed, non-warm-up sets).
    static func volume(_ sessions: [WorkoutSession], from start: Date, to end: Date) -> [Muscle: Double] {
        var totals: [Muscle: Double] = [:]
        for s in sessions where s.status == .completed && s.date >= start && s.date < end {
            for e in s.exercises {
                let sets = Double(e.sets.filter { $0.done && !$0.isWarmup }.count)
                guard sets > 0 else { continue }
                for (m, c) in ExerciseCatalog.credits(forName: e.name, id: e.catalogID, muscleLabel: e.muscle) {
                    totals[m, default: 0] += c * sets
                }
            }
        }
        return totals
    }

    /// Training load: every completed session that trains a muscle makes it a little darker
    /// (primary target 1.0, secondary 0.5, counted once per session however many sets), and each session's
    /// share fades with a half-life (default 7 days). So a muscle trained often stays dark, one left alone fades
    /// back to light, and a body trained evenly shows one even shade.
    static func load(_ sessions: [WorkoutSession], now: Date = .now, halfLifeDays: Double = loadHalfLifeDays) -> [Muscle: Double] {
        var totals: [Muscle: Double] = [:]
        let lambda = log(2) / (halfLifeDays * 86_400)
        for s in sessions where s.status == .completed {
            let when = s.finishedAt ?? s.date
            let age = now.timeIntervalSince(when)
            guard age >= 0, age < 90 * 86_400 else { continue }
            let decay = exp(-lambda * age)
            var credit: [Muscle: Double] = [:]
            for e in s.exercises where e.sets.contains(where: { $0.done && !$0.isWarmup }) {
                for (m, c) in ExerciseCatalog.credits(forName: e.name, id: e.catalogID, muscleLabel: e.muscle) {
                    credit[m] = max(credit[m] ?? 0, c)
                }
            }
            for (m, c) in credit { totals[m, default: 0] += c * decay }
        }
        return totals
    }

    static let loadHalfLifeDays = 7.0
    /// Sessions a week per muscle that count as "fully trained" (research supports about twice a week).
    static let targetSessionsPerWeek = 2.0

    /// Load against the steady level reached by training a muscle `targetSessionsPerWeek` times a week:
    /// about 1 means "fully trained", above 1.2 is overreaching, near 0 is untrained or faded.
    static func loadRatio(_ load: [Muscle: Double]) -> [Muscle: Double] {
        let meanLifeDays = loadHalfLifeDays / log(2)
        let steady = targetSessionsPerWeek * meanLifeDays / 7
        var out: [Muscle: Double] = [:]
        for (m, l) in load where l > 0.01 { out[m] = l / steady }
        return out
    }

    /// Hours-since-trained rule: <24 h fatigued, 24-48 h recovering, >48 h ready. Poor recovery stretches the windows.
    static func states(_ sessions: [WorkoutSession], now: Date = .now, poorRecovery: Bool = false) -> [MuscleState] {
        let day: TimeInterval = 86_400
        let thisWeek = volume(sessions, from: now.addingTimeInterval(-7 * day), to: now.addingTimeInterval(day))
        let lastWeek = volume(sessions, from: now.addingTimeInterval(-14 * day), to: now.addingTimeInterval(-7 * day))
        var last: [Muscle: Date] = [:]
        for s in sessions where s.status == .completed {
            let when = s.finishedAt ?? s.date
            for e in s.exercises where e.sets.contains(where: { $0.done && !$0.isWarmup }) {
                for (m, c) in ExerciseCatalog.credits(forName: e.name, id: e.catalogID, muscleLabel: e.muscle) where c >= 1 {
                    if last[m].map({ when > $0 }) ?? true { last[m] = when }
                }
            }
        }
        let stretch = poorRecovery ? 1.5 : 1.0
        return Muscle.allCases.map { m in
            var r = Readiness.ready
            if let t = last[m] {
                let hours = now.timeIntervalSince(t) / 3600
                if hours < 24 * stretch { r = .fatigued } else if hours < 48 * stretch { r = .recovering }
            }
            return MuscleState(muscle: m, setsThisWeek: thisWeek[m] ?? 0, setsLastWeek: lastWeek[m] ?? 0,
                               lastTrained: last[m], readiness: r)
        }
    }

    /// Compact text for the planner prompt.
    static func promptSummary(_ states: [MuscleState], lagging: Set<Muscle>) -> String {
        states.filter { $0.setsThisWeek > 0 || $0.lastTrained != nil || lagging.contains($0.muscle) || Muscle.headline.contains($0.muscle) }
            .map { s in
                let t = s.muscle.weeklyTarget
                let ago = s.lastTrained.map { "\(Int(Date.now.timeIntervalSince($0) / 3600))h ago" } ?? "not trained recently"
                return "\(s.muscle.rawValue): \(s.setsThisWeek.clean) sets last 7d (target \(Int(t.lowerBound))-\(Int(t.upperBound)), prior week \(s.setsLastWeek.clean)), \(s.readiness.rawValue), last trained \(ago)\(lagging.contains(s.muscle) ? ", LAGGING" : "")"
            }.joined(separator: "\n")
    }
}
