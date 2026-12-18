import Foundation
import SwiftUI

/// One change to the discipline score, shown in the log.
struct DisciplineEvent: Identifiable, Hashable {
    var id: String { "\(date.timeIntervalSince1970)-\(reason)" }
    var date: Date
    var points: Int
    var reason: String
    var symbol: String
}

/// Score levels. A rank is held only while the score stays at or above its level.
struct DisciplineRank: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var minScore: Int
    var symbol: String

    static let all: [DisciplineRank] = [
        DisciplineRank(name: "Rookie", minScore: 0, symbol: "figure.walk"),
        DisciplineRank(name: "Regular", minScore: 50, symbol: "figure.strengthtraining.traditional"),
        DisciplineRank(name: "Committed", minScore: 150, symbol: "flame.fill"),
        DisciplineRank(name: "Disciplined", minScore: 300, symbol: "shield.lefthalf.filled"),
        DisciplineRank(name: "Relentless", minScore: 600, symbol: "bolt.fill"),
        DisciplineRank(name: "Iron Will", minScore: 1000, symbol: "crown.fill"),
        DisciplineRank(name: "Legend", minScore: 2000, symbol: "star.circle.fill"),
    ]
    static let offTrack = DisciplineRank(name: "Off track", minScore: Int.min, symbol: "exclamationmark.triangle.fill")

    static func of(_ score: Int) -> DisciplineRank { all.last { score >= $0.minScore } ?? offTrack }
    static func next(after score: Int) -> DisciplineRank? { all.first { $0.minScore > score } }
}

/// Milestones that stay once earned, plus rank badges that come and go with the score.
struct Badge: Identifiable, Hashable {
    var id: String
    var name: String
    var detail: String
    var symbol: String
    var earned: Bool
    var isRank = false
}

struct DisciplineReport {
    var score: Int
    var events: [DisciplineEvent]      // newest first
    var cleanStreak: Int               // days in a row without losing points
    var bestCleanStreak: Int
    var missStreak: Int                // planned workouts missed in a row right now
    var gapDays: Int                   // days in a row with nothing scheduled or done
    var badges: [Badge]

    var rank: DisciplineRank { DisciplineRank.of(score) }
    var nextRank: DisciplineRank? { DisciplineRank.next(after: score) }
    var earnedBadges: [Badge] { badges.filter(\.earned) }

    var weekPoints: Int {
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        return events.filter { $0.date >= weekAgo }.reduce(0) { $0 + $1.points }
    }
}

/// Turns the training log into the discipline score. Rules (agreed with the athlete, tunable here):
/// +10 workout done on time, +5 done late, +3 planned rest day, +15 perfect week;
/// -2 per snooze, -5 per postpone; missed planned workouts -10, -20, -30… per miss in a row
/// (reset by the next completed workout); after 3 days with nothing scheduled or done,
/// -5, -10, -15… each day until a session is scheduled. The score can go negative.
enum DisciplineEngine {
    enum Points {
        static let onTime = 10
        static let late = 5
        static let restDay = 3
        static let perfectWeek = 15
        static let snooze = -2
        static let postpone = -5
        static let missStep = -10
        static let missCap = 5
        static let gapStep = -5
        static let gapGrace = 3
        static let lateAfter: TimeInterval = 2 * 3600
    }

    private static let startKey = "discipline.start"

    /// The day scoring starts: first launch, or the first scheduled session if earlier.
    static func startDate(_ sessions: [WorkoutSession]) -> Date {
        let cal = Calendar.current
        let stored = UserDefaults.standard.object(forKey: startKey) as? Date
        if stored == nil { UserDefaults.standard.set(Date.now, forKey: startKey) }
        let firstSession = sessions.filter { $0.status != .planned }.map(\.date).min()
        return cal.startOfDay(for: [stored ?? .now, firstSession ?? .now].min() ?? .now)
    }

    static func compute(sessions: [WorkoutSession], profile: UserProfile, now: Date = .now) -> DisciplineReport {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = startDate(sessions)
        let real = sessions.filter { $0.status != .planned }   // drafts don't count as scheduled
        let byDay = Dictionary(grouping: real) { cal.startOfDay(for: $0.date) }

        var events: [DisciplineEvent] = []
        var penaltyDays = Set<Date>()
        var misses = 0
        var gap = 0
        var day = start

        while day <= today {
            let isToday = day == today
            let endOfDay = cal.date(byAdding: .day, value: 1, to: day) ?? day
            let todays = (byDay[day] ?? []).sorted { $0.date < $1.date }

            for s in todays {
                switch s.status {
                case .completed:
                    let late = (s.startedAt ?? s.date).timeIntervalSince(s.date) > Points.lateAfter
                    events.append(DisciplineEvent(date: s.finishedAt ?? s.date, points: late ? Points.late : Points.onTime,
                                                  reason: "\(s.title) done\(late ? " late" : "")",
                                                  symbol: late ? "clock.badge.checkmark" : "checkmark.seal.fill"))
                    misses = 0
                case .skipped:
                    misses += 1
                    events.append(missEvent(s, misses: misses))
                    penaltyDays.insert(day)
                case .locked, .inProgress:
                    if !isToday {
                        misses += 1
                        events.append(missEvent(s, misses: misses))
                        penaltyDays.insert(day)
                    }
                case .planned:
                    break
                }
                if s.snoozeCount > 0 {
                    events.append(DisciplineEvent(date: s.date, points: Points.snooze * s.snoozeCount,
                                                  reason: "Snoozed \(s.title)\(s.snoozeCount > 1 ? " ×\(s.snoozeCount)" : "")", symbol: "zzz"))
                    penaltyDays.insert(day)
                }
                if s.postponeCount > 0 {
                    events.append(DisciplineEvent(date: s.date, points: Points.postpone * s.postponeCount,
                                                  reason: "Postponed \(s.title)\(s.postponeCount > 1 ? " ×\(s.postponeCount)" : "")",
                                                  symbol: "calendar.badge.clock"))
                    penaltyDays.insert(day)
                }
            }

            if todays.isEmpty {
                if !isToday {
                    gap += 1
                    let scheduledAhead = real.contains { s in
                        s.date >= endOfDay && (s.createdAt ?? s.date.addingTimeInterval(-86_400)) <= endOfDay
                    }
                    let weekday = cal.component(.weekday, from: day)
                    if gap > Points.gapGrace && !scheduledAhead {
                        let n = gap - Points.gapGrace
                        events.append(DisciplineEvent(date: day.addingTimeInterval(20 * 3600), points: Points.gapStep * n,
                                                      reason: "\(gap) days with nothing scheduled", symbol: "calendar.badge.exclamationmark"))
                        penaltyDays.insert(day)
                    } else if !profile.trainingDays.contains(weekday) {
                        events.append(DisciplineEvent(date: day.addingTimeInterval(20 * 3600), points: Points.restDay,
                                                      reason: "Planned rest day", symbol: "bed.double.fill"))
                    }
                }
            } else {
                gap = 0
            }

            // Perfect week bonus when the week ends (Sunday night in most locales).
            if let week = cal.dateInterval(of: .weekOfYear, for: day),
               cal.date(byAdding: .day, value: 1, to: day) == week.end, !isToday {
                let planned = real.filter { week.contains($0.date) }
                if !planned.isEmpty && planned.allSatisfy({ $0.status == .completed }) {
                    events.append(DisciplineEvent(date: day.addingTimeInterval(22 * 3600), points: Points.perfectWeek,
                                                  reason: "Perfect week: every planned session done", symbol: "star.fill"))
                }
            }
            day = endOfDay
        }

        let score = events.reduce(0) { $0 + $1.points }
        var clean = 0, best = 0, run = 0
        var d = start
        while d < today {
            if penaltyDays.contains(d) { run = 0 } else { run += 1; best = max(best, run) }
            d = cal.date(byAdding: .day, value: 1, to: d) ?? today
        }
        clean = run
        return DisciplineReport(score: score, events: events.sorted { $0.date > $1.date }, cleanStreak: clean,
                                bestCleanStreak: best, missStreak: misses, gapDays: gap,
                                badges: badges(sessions: sessions, events: events, score: score, bestClean: best))
    }

    private static func missEvent(_ s: WorkoutSession, misses: Int) -> DisciplineEvent {
        DisciplineEvent(date: s.date, points: Points.missStep * min(misses, Points.missCap),
                        reason: "Missed \(s.title)\(misses > 1 ? " (\(misses) in a row)" : "")", symbol: "xmark.octagon.fill")
    }

    // MARK: Badges

    static func badges(sessions: [WorkoutSession], events: [DisciplineEvent], score: Int, bestClean: Int) -> [Badge] {
        let done = sessions.filter { $0.status == .completed }
        let cal = Calendar.current
        func hour(_ s: WorkoutSession) -> Int { cal.component(.hour, from: s.startedAt ?? s.date) }
        let bestWeeks = bestWeekStreak(done)
        let comeback: Bool = {
            var misses = 0
            for s in sessions.filter({ $0.status != .planned }).sorted(by: { $0.date < $1.date }) {
                if s.status == .skipped || (s.status == .locked && s.date < cal.startOfDay(for: .now)) { misses += 1 }
                if s.status == .completed { if misses >= 2 { return true }; misses = 0 }
            }
            return false
        }()

        var list: [Badge] = [
            Badge(id: "first", name: "First rep", detail: "Finish your first session", symbol: "1.circle.fill", earned: done.count >= 1),
            Badge(id: "ten", name: "Ten strong", detail: "Finish 10 sessions", symbol: "10.circle.fill", earned: done.count >= 10),
            Badge(id: "25", name: "Quarter century", detail: "Finish 25 sessions", symbol: "25.circle.fill", earned: done.count >= 25),
            Badge(id: "50", name: "Fifty", detail: "Finish 50 sessions", symbol: "50.circle.fill", earned: done.count >= 50),
            Badge(id: "100", name: "Centurion", detail: "Finish 100 sessions", symbol: "100.circle.fill", earned: done.count >= 100),
            Badge(id: "perfect", name: "Perfect week", detail: "Do every planned session in a week",
                  symbol: "star.fill", earned: events.contains { $0.reason.hasPrefix("Perfect week") }),
            Badge(id: "weeks4", name: "Month of iron", detail: "Train 4 weeks in a row", symbol: "flame.fill", earned: bestWeeks >= 4),
            Badge(id: "weeks12", name: "Quarter of iron", detail: "Train 12 weeks in a row", symbol: "flame.circle.fill", earned: bestWeeks >= 12),
            Badge(id: "clean14", name: "Clean fortnight", detail: "14 days without losing a point", symbol: "checkmark.shield.fill", earned: bestClean >= 14),
            Badge(id: "clean30", name: "Clean month", detail: "30 days without losing a point", symbol: "shield.checkered", earned: bestClean >= 30),
            Badge(id: "early", name: "Early bird", detail: "Start a session before 7 am", symbol: "sunrise.fill", earned: done.contains { hour($0) < 7 }),
            Badge(id: "night", name: "Night owl", detail: "Start a session after 9 pm", symbol: "moon.stars.fill", earned: done.contains { hour($0) >= 21 }),
            Badge(id: "pr", name: "PR hunter", detail: "Set a personal record", symbol: "trophy.fill",
                  earned: done.contains { $0.summary?.contains("PRs:") == true }),
            Badge(id: "tonnage", name: "Ten tonnes", detail: "Lift 10,000 in one session", symbol: "scalemass.fill",
                  earned: done.contains { $0.volume >= 10_000 }),
            Badge(id: "comeback", name: "Comeback", detail: "Train again after missing two in a row", symbol: "arrow.uturn.up.circle.fill",
                  earned: comeback),
        ]
        list += DisciplineRank.all.dropFirst().map {
            Badge(id: "rank.\($0.name)", name: $0.name, detail: "Hold a score of \($0.minScore)+", symbol: $0.symbol,
                  earned: score >= $0.minScore, isRank: true)
        }
        return list
    }

    static func bestWeekStreak(_ done: [WorkoutSession]) -> Int {
        let cal = Calendar.current
        let weeks = Set(done.compactMap { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start }).sorted()
        var best = 0, run = 0
        var prev: Date?
        for w in weeks {
            if let p = prev, cal.date(byAdding: .weekOfYear, value: 1, to: p) == w { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = w
        }
        return best
    }
}
