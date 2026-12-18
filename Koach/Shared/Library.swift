import Foundation

/// Offline defaults so the app is useful before an API key is added, and a fallback when the AI is unreachable.
enum Library {
    struct Template {
        var name: String
        var muscle: String
        var sets: Int
        var reps: String
        var tempo: String
        var rest: Int
        var superset: String? = nil
        var failureLast = false
        var cues: String
        var safety: String
    }

    static let templates: [String: [Template]] = [
        "Push": [
            Template(name: "Barbell Bench Press", muscle: "Chest", sets: 4, reps: "6-8", tempo: "3-1-1-0", rest: 150,
                     cues: "Pin shoulder blades, feet driving, bar to lower chest, press back toward the face.",
                     safety: "Set safeties. Elbows about 45° from the torso to spare the shoulders."),
            Template(name: "Incline Dumbbell Press", muscle: "Upper chest", sets: 3, reps: "8-10", tempo: "3-1-1-0", rest: 120,
                     cues: "30° bench, deep stretch at the bottom, squeeze without clanking the bells.",
                     safety: "Don't let the elbows flare past the shoulders in the stretch."),
            Template(name: "Seated Dumbbell Shoulder Press", muscle: "Front delts", sets: 3, reps: "8-10", tempo: "2-0-1-0", rest: 90,
                     cues: "Ribs down, press slightly in front of the head.",
                     safety: "Stop if you feel a pinch at the top of the shoulder."),
            Template(name: "Cable Lateral Raise", muscle: "Side delts", sets: 3, reps: "12-15", tempo: "2-1-1-1", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Lead with the elbow, raise out not up, pause at shoulder height.",
                     safety: "Keep traps quiet; lighter is better here."),
            Template(name: "Overhead Cable Triceps Extension", muscle: "Triceps", sets: 3, reps: "10-12", tempo: "3-1-1-0", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Full stretch behind the head, elbows stay pointed forward.",
                     safety: "Brace the core so the lower back doesn't arch."),
        ],
        "Pull": [
            Template(name: "Weighted Pull-Up", muscle: "Lats", sets: 4, reps: "6-8", tempo: "3-1-1-0", rest: 150,
                     cues: "Start from a dead hang, drive elbows to the hips, chest to the bar.",
                     safety: "Control the bottom; no kipping."),
            Template(name: "Chest-Supported Row", muscle: "Upper back", sets: 3, reps: "8-10", tempo: "2-1-1-1", rest: 120,
                     cues: "Pull to the lower ribs, squeeze shoulder blades for one second.",
                     safety: "Keep the chest on the pad to protect the lower back."),
            Template(name: "Single-Arm Cable Pulldown", muscle: "Lats", sets: 3, reps: "10-12", tempo: "3-0-1-1", rest: 75,
                     cues: "Reach long at the top, pull the elbow down into the back pocket.",
                     safety: "No torso twisting to cheat the weight."),
            Template(name: "Reverse Pec Deck", muscle: "Rear delts", sets: 3, reps: "12-15", tempo: "2-1-1-1", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Arms long, sweep wide, think about the back of the shoulder.",
                     safety: "Light enough to stay strict."),
            Template(name: "Incline Dumbbell Curl", muscle: "Biceps", sets: 3, reps: "10-12", tempo: "3-1-1-0", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Arms hang behind the body for a full stretch, no swinging.",
                     safety: "Keep the elbows still."),
        ],
        "Legs": [
            Template(name: "Back Squat", muscle: "Quads", sets: 4, reps: "5-8", tempo: "3-1-1-0", rest: 180,
                     cues: "Big breath, brace, knees track over toes, hit depth with control.",
                     safety: "Use safety bars. Stop the set if the lower back rounds."),
            Template(name: "Romanian Deadlift", muscle: "Hamstrings", sets: 3, reps: "8-10", tempo: "3-1-1-0", rest: 150,
                     cues: "Hips back, soft knees, bar close to the legs, feel the hamstring stretch.",
                     safety: "Neutral spine; stop where the hips stop moving back."),
            Template(name: "Bulgarian Split Squat", muscle: "Glutes", sets: 3, reps: "8-10", tempo: "3-0-1-0", rest: 90,
                     cues: "Lean slightly forward for glutes, front heel stays down.",
                     safety: "Hold support if balance limits the set."),
            Template(name: "Leg Extension", muscle: "Quads", sets: 3, reps: "12-15", tempo: "2-1-1-1", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Squeeze at the top for a full second.",
                     safety: "Pad sits just above the ankle."),
            Template(name: "Seated Leg Curl", muscle: "Hamstrings", sets: 3, reps: "10-12", tempo: "3-1-1-0", rest: 60,
                     superset: "A", failureLast: true,
                     cues: "Lean forward for a bigger stretch, control the return.",
                     safety: "Lock the thigh pad down tight."),
            Template(name: "Standing Calf Raise", muscle: "Calves", sets: 4, reps: "10-12", tempo: "2-2-1-1", rest: 60,
                     cues: "Two-second pause in the bottom stretch.",
                     safety: "No bouncing."),
        ],
        "Core & Extras": [
            Template(name: "Hanging Leg Raise", muscle: "Abs", sets: 3, reps: "10-15", tempo: "2-1-1-0", rest: 60,
                     cues: "Curl the pelvis up, don't just lift the legs.",
                     safety: "Stop swinging between reps."),
            Template(name: "Cable Crunch", muscle: "Abs", sets: 3, reps: "12-15", tempo: "2-1-1-1", rest: 60,
                     superset: "A", cues: "Ribs to hips, hips stay still.", safety: "Neck neutral."),
            Template(name: "Pallof Press", muscle: "Obliques", sets: 3, reps: "10 each", tempo: "1-2-1-0", rest: 45,
                     superset: "A", cues: "Resist the rotation, press straight out.", safety: "Soft knees."),
            Template(name: "Face Pull", muscle: "Rear delts", sets: 3, reps: "15", tempo: "2-1-1-1", rest: 60,
                     cues: "Pull to the forehead, thumbs back, external rotation at the end.",
                     safety: "Great for shoulder health; keep it light."),
            Template(name: "Hammer Curl", muscle: "Forearms", sets: 3, reps: "10-12", tempo: "3-0-1-0", rest: 60,
                     superset: "B", failureLast: true, cues: "Neutral grip, no swing.", safety: "Elbows pinned."),
            Template(name: "Dips", muscle: "Triceps", sets: 3, reps: "8-12", tempo: "3-0-1-0", rest: 90,
                     superset: "B", failureLast: true, cues: "Slight lean, controlled depth.",
                     safety: "Stop at a depth with no shoulder pain."),
        ],
    ]

    static let stretches: [String: [StretchItem]] = [
        "Chest": [StretchItem(name: "Doorway Pec Stretch", target: "Chest", seconds: 45,
                              steps: ["Forearm on the door frame at shoulder height", "Step through until you feel the chest open", "Breathe slowly, switch sides"],
                              postureCues: ["Ribs down", "Shoulder away from the ear", "Don't arch the lower back"], symbol: "figure.cooldown")],
        "Shoulders": [StretchItem(name: "Cross-Body Shoulder Stretch", target: "Rear delts", seconds: 30,
                                  steps: ["Bring one arm across the chest", "Hold above the elbow with the other hand", "Gently draw it closer"],
                                  postureCues: ["Shoulder stays down", "Don't rotate the torso"], symbol: "figure.arms.open")],
        "Triceps": [StretchItem(name: "Overhead Triceps Stretch", target: "Triceps", seconds: 30,
                                steps: ["Reach one hand down the upper back", "Use the other hand to ease the elbow back"],
                                postureCues: ["Head stays tall", "Ribs tucked"], symbol: "figure.flexibility")],
        "Back": [StretchItem(name: "Child's Pose Lat Reach", target: "Lats", seconds: 45,
                             steps: ["Kneel, sit back on the heels", "Walk the hands forward then to one side", "Breathe into the side ribs"],
                             postureCues: ["Hips heavy toward heels", "Neck relaxed"], symbol: "figure.mind.and.body"),
                 StretchItem(name: "Cat-Cow", target: "Spine", seconds: 40,
                             steps: ["On hands and knees", "Round the back up, then let the chest sink", "Move with the breath"],
                             postureCues: ["Hands under shoulders", "Knees under hips"], symbol: "figure.yoga")],
        "Biceps": [StretchItem(name: "Wall Biceps Stretch", target: "Biceps", seconds: 30,
                               steps: ["Palm on the wall behind you, thumb up", "Turn the body away slowly"],
                               postureCues: ["Elbow straight but not locked"], symbol: "figure.flexibility")],
        "Legs": [StretchItem(name: "Couch Stretch", target: "Quads and hip flexors", seconds: 60,
                             steps: ["Back knee against the wall or bench", "Front foot forward in a lunge", "Squeeze the glute of the back leg"],
                             postureCues: ["Tuck the pelvis", "Torso upright"], symbol: "figure.strengthtraining.functional"),
                 StretchItem(name: "Seated Hamstring Stretch", target: "Hamstrings", seconds: 45,
                             steps: ["Sit with one leg straight", "Hinge forward from the hips"],
                             postureCues: ["Long spine, don't round", "Toes up"], symbol: "figure.cooldown"),
                 StretchItem(name: "Figure-Four Glute Stretch", target: "Glutes", seconds: 45,
                             steps: ["Lie on your back, ankle over opposite knee", "Pull the bottom thigh toward you"],
                             postureCues: ["Head down", "Knee pushed gently away"], symbol: "figure.pilates"),
                 StretchItem(name: "Wall Calf Stretch", target: "Calves", seconds: 30,
                             steps: ["Hands on the wall, one leg back", "Press the back heel down"],
                             postureCues: ["Back knee straight", "Toes forward"], symbol: "figure.walk")],
        "Core": [StretchItem(name: "Cobra", target: "Abs", seconds: 30,
                             steps: ["Lie face down, hands under shoulders", "Press the chest up gently"],
                             postureCues: ["Hips on the floor", "Shoulders down"], symbol: "figure.yoga")],
    ]

    static func stretches(forFocus focus: String) -> [StretchItem] {
        let f = focus.lowercased()
        var keys: [String] = []
        if f.contains("push") || f.contains("chest") { keys += ["Chest", "Shoulders", "Triceps"] }
        if f.contains("pull") || f.contains("back") { keys += ["Back", "Biceps", "Shoulders"] }
        if f.contains("leg") || f.contains("lower") { keys += ["Legs"] }
        if f.contains("core") || f.contains("accessor") { keys += ["Core", "Back", "Shoulders"] }
        if keys.isEmpty { keys = ["Chest", "Back", "Legs"] }
        var seen = Set<String>()
        return keys.flatMap { stretches[$0] ?? [] }.filter { seen.insert($0.name).inserted }
    }

    static let motivation = [
        "Own the negative. Three seconds down, every rep.",
        "This set is the one that builds you. Make it count.",
        "Your coach isn't here. Your standards are.",
        "Breathe, brace, go. Quality over ego.",
        "Two years of work got you here. Add one more brick today.",
        "Last set: leave nothing on the bar, keep the form.",
        "Rest is part of the work. Stay off your phone, stay in the zone.",
        "Slow down. Tension builds muscle, momentum builds excuses.",
    ]

    /// Builds an offline plan from the template for a split day, applying simple progressive overload from history.
    static func offlinePlan(focus: String, history: [WorkoutSession]) -> PlanDTO {
        let aliases = ["Upper": "Push", "Lower": "Legs", "Chest": "Push", "Shoulders": "Push", "Arms": "Pull",
                       "Back": "Pull", "Core": "Core & Extras", "Full": "Legs"]
        let key = templates.keys.first { focus.localizedCaseInsensitiveContains($0) }
            ?? aliases.first { focus.localizedCaseInsensitiveContains($0.key) }?.value ?? "Push"
        let lastByName: [String: ExerciseEntry] = history
            .filter { $0.status == .completed }
            .flatMap(\.orderedExercises)
            .reduce(into: [:]) { dict, e in if dict[e.name] == nil { dict[e.name] = e } }
        let exercises = (templates[key] ?? []).enumerated().map { i, t -> PlanDTO.Exercise in
            var weight = 0.0
            if let last = lastByName[t.name] {
                let done = last.orderedSets.filter { $0.done && !$0.isWarmup }
                let top = Int(t.reps.split(whereSeparator: { !$0.isNumber }).last ?? "") ?? 10
                weight = done.map(\.weight).max() ?? last.targetWeight
                if !done.isEmpty && done.allSatisfy({ $0.reps >= top }) { weight += weight >= 40 ? 2.5 : 1 }
            }
            let step = 2.5
            let warmups: [PlanDTO.WarmupSet]? = i == 0 && weight > 0
                ? [PlanDTO.WarmupSet(reps: 8, weight: (weight * 0.5 / step).rounded() * step),
                   PlanDTO.WarmupSet(reps: 4, weight: (weight * 0.75 / step).rounded() * step)]
                : nil
            return PlanDTO.Exercise(exerciseId: ExerciseCatalog.match(name: t.name)?.id, name: t.name, muscle: t.muscle,
                                    supersetGroup: t.superset, warmupSets: warmups, sets: t.sets,
                                    targetReps: t.reps, targetWeight: weight, tempo: t.tempo, restSeconds: t.rest,
                                    technique: t.failureLast ? "Last set to failure" : nil,
                                    lastSetToFailure: t.failureLast, cues: t.cues, safety: t.safety)
        }
        return PlanDTO(title: key, focus: key, rationale: "Offline plan from your split. Add an AI key in Settings for plans built from your full history and check-ins.",
                       warmup: "5 min easy cardio, then 2 ramp-up sets on the first lift (50% x 8, 75% x 4).",
                       exercises: exercises, stretches: stretches(forFocus: key), motivation: motivation)
    }
}
