import Foundation
import SwiftUI
import SwiftData
import ActivityKit
import AVFoundation
import WidgetKit

// MARK: - Lock Screen / Dynamic Island rest timer

/// Starts, extends and ends the rest-timer Live Activity.
@MainActor
enum RestActivity {
    private static var current: Activity<RestActivityAttributes>? {
        Activity<RestActivityAttributes>.activities.first
    }

    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func start(session: WorkoutSession, endsAt: Date, total: Int, nextUp: String) {
        let sets = session.allSets
        let state = RestActivityAttributes.ContentState(
            endsAt: endsAt, startedAt: endsAt.addingTimeInterval(-TimeInterval(total)), nextUp: nextUp,
            setsDone: sets.filter(\.done).count, setsTotal: sets.count)
        // Keep the activity around a minute after the rest ends, showing "Go!".
        let content = ActivityContent(state: state, staleDate: endsAt.addingTimeInterval(60))
        Task {
            if let current {
                await current.update(content)
            } else if isAvailable {
                _ = try? Activity.request(attributes: RestActivityAttributes(sessionTitle: session.title),
                                          content: content, pushType: nil)
            }
        }
    }

    static func end() {
        Task {
            for activity in Activity<RestActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

// MARK: - Spoken cues

/// Reads short coaching cues aloud on the gym floor: the rest length, a ten-second warning
/// and what's next when the rest is over. Ducks music instead of stopping it.
@MainActor
final class VoiceCoach {
    static let shared = VoiceCoach()
    static let enabledKey = "voice.cues"

    private let synth = AVSpeechSynthesizer()

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    func say(_ text: String) {
        guard Self.enabled, !text.isEmpty else { return }
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? audio.setActive(true)
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        synth.speak(utterance)
        Task {
            try? await Task.sleep(for: .seconds(6))
            if !self.synth.isSpeaking { try? audio.setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    /// "Bench press, set 2. 8 reps at 60 kilos."
    static func cue(for set: SetEntry?, unit: WeightUnit) -> String {
        guard let set, let e = set.exercise else { return "That's the last set. Great work, time to stretch." }
        let label = set.isWarmup ? "warm-up set" : "set \((e.workingSets.firstIndex { $0 === set } ?? 0) + 1)"
        var line = "\(e.name), \(label). \(set.reps) reps"
        if set.toFailure { line += " to failure" }
        if set.weight > 0 {
            let w = set.weight.rounded() == set.weight ? String(Int(set.weight)) : String(format: "%.1f", set.weight)
            line += " at \(w) \(unit == .kg ? "kilos" : "pounds")"
        }
        return line + "."
    }

    static func restLine(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0
            ? "Rest \(seconds / 60) minute\(seconds == 60 ? "" : "s")."
            : seconds > 60 ? "Rest \(seconds / 60) minute \(seconds % 60)." : "Rest \(seconds) seconds."
    }
}

// MARK: - Widgets

/// Writes the summary the Home and Lock Screen widgets show, and reloads them if it changed.
@MainActor
enum WidgetSync {
    static func refresh(_ context: ModelContext) {
        let profile = ProfileStore.load()
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let start = Calendar.current.startOfDay(for: .now)
        let food = (try? context.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.date >= start }))) ?? []

        let today = sessions.first { Calendar.current.isDateInToday($0.date) && $0.status != .skipped }
        let upcoming = sessions
            .filter { $0.date >= start && ($0.status == .locked || $0.status == .inProgress || $0.status == .planned) }
            .min { $0.date < $1.date }
        let shown = today ?? upcoming

        let report = DisciplineEngine.compute(sessions: sessions, profile: profile)
        let targets = DayTargets.make(profile, training: today.map { $0.status != .planned } ?? false).macros
        let rank = report.rank
        let next = report.nextRank
        let floor = rank.minScore == Int.min ? min(report.score, 0) : rank.minScore
        let progress = next.map { Double(report.score - floor) / Double(max($0.minScore - floor, 1)) } ?? 1

        let snapshot = WidgetSnapshot(
            next: shown.map { s in
                let sets = s.allSets
                return .init(title: s.title, focus: s.focus, date: s.date, status: s.statusRaw,
                             exercises: s.orderedExercises.map(\.name),
                             setsDone: sets.filter(\.done).count, setsTotal: sets.count)
            },
            disciplineScore: report.score, rank: rank.name, rankSymbol: rank.symbol,
            nextRank: next?.name, pointsToNextRank: next.map { $0.minScore - report.score }, rankProgress: progress,
            weekStreak: Stats.weekStreak(sessions),
            caloriesEaten: food.reduce(0) { $0 + $1.calories }, calorieTarget: targets.calories,
            proteinEaten: food.reduce(0) { $0 + $1.protein }, proteinTarget: targets.protein,
            updated: .now)
        if WidgetStore.save(snapshot) { WidgetCenter.shared.reloadAllTimelines() }
    }
}
