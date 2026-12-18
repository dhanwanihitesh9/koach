import SwiftUI
import UserNotifications

/// WhatsApp-friendly text: *bold* and line breaks render well in WhatsApp, Messages and email.
enum ShareFormatter {
    static func routine(_ s: WorkoutSession, unit: WeightUnit) -> String {
        var lines = ["*\(AppInfo.name) · \(s.title)*",
                     s.date.formatted(date: .complete, time: .shortened),
                     "Focus: \(s.focus)", ""]
        if !s.warmup.isEmpty { lines += ["Warm-up: \(s.warmup)", ""] }
        var lastGroup: String?
        for (i, e) in s.orderedExercises.enumerated() {
            if let g = e.supersetGroup, g != lastGroup { lines.append("Superset \(g):") }
            lastGroup = e.supersetGroup
            let prefix = e.supersetGroup != nil ? "  " : ""
            let load = e.targetWeight > 0 ? " @ \(e.targetWeight.clean) \(unit.rawValue)" : ""
            lines.append("\(prefix)\(i + 1). \(e.name): \(e.workingSets.count) x \(e.targetReps)\(load), tempo \(e.tempo), rest \(e.restSeconds)s")
            if !e.technique.isEmpty { lines.append("\(prefix)   ↳ \(e.technique)") }
        }
        if !s.coachNote.isEmpty { lines += ["", "Coach: \(s.coachNote)"] }
        return lines.joined(separator: "\n")
    }

    static func result(_ s: WorkoutSession, unit: WeightUnit) -> String {
        var lines = ["*\(AppInfo.name) · \(s.title) done ✅*",
                     s.date.formatted(date: .abbreviated, time: .omitted)]
        if let start = s.startedAt, let end = s.finishedAt {
            lines.append("Time: \(Int(end.timeIntervalSince(start) / 60)) min · Sets: \(s.doneSets)/\(s.totalSets) · Volume: \(Int(s.volume)) \(unit.rawValue)")
        }
        lines.append("")
        for e in s.orderedExercises {
            let sets = e.orderedSets.filter(\.done).map { "\($0.weight.clean)x\($0.reps)\($0.toFailure ? "F" : "")" }
            guard !sets.isEmpty else { continue }
            lines.append("• \(e.name): \(sets.joined(separator: ", "))")
        }
        if let summary = s.summary, !summary.isEmpty { lines += ["", summary] }
        return lines.joined(separator: "\n")
    }
}

/// A rendered image card for sharing a finished session.
struct SessionShareCard: View {
    let session: WorkoutSession
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(AppInfo.name.uppercased()).font(.caption.bold()).tracking(2)
                Spacer()
                Text(session.date.formatted(date: .abbreviated, time: .omitted)).font(.caption)
            }
            .foregroundStyle(.white.opacity(0.85))
            Text(session.title).font(.largeTitle.bold()).foregroundStyle(.white)
            HStack(spacing: 24) {
                stat("\(session.doneSets)", "sets")
                stat("\(Int(session.volume))", "\(unit.rawValue) volume")
                if let a = session.startedAt, let b = session.finishedAt { stat("\(Int(b.timeIntervalSince(a) / 60))", "min") }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(session.orderedExercises) { e in
                    let best = e.orderedSets.filter(\.done).max { $0.estimated1RM < $1.estimated1RM }
                    HStack {
                        Text(e.name).lineLimit(1)
                        Spacer()
                        if let best { Text("\(best.weight.clean) × \(best.reps)").monospacedDigit() }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white)
                }
            }
        }
        .padding(24)
        .frame(width: 380)
        .background(Theme.gradient)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(label).font(.caption)
        }
        .foregroundStyle(.white)
    }

    @MainActor
    func renderImage() -> Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

// MARK: - Notifications

enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Weekly "your session starts" reminders, the commitment your coach used to provide.
    static func scheduleSessions(profile: UserProfile) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (1...7).map { "session.\($0)" })
        for weekday in profile.trainingDays {
            let content = UNMutableNotificationContent()
            content.title = "Session in 30 minutes"
            content.body = "Your plan is locked. Pack the bag, head out. No skipping."
            content.sound = .default
            var comps = DateComponents()
            comps.weekday = weekday
            let total = profile.sessionHour * 60 + profile.sessionMinute - 30
            comps.hour = (total / 60 + 24) % 24
            comps.minute = (total % 60 + 60) % 60
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            center.add(UNNotificationRequest(identifier: "session.\(weekday)", content: content, trigger: trigger))
        }
        // Evening nudge to plan tomorrow.
        let plan = UNMutableNotificationContent()
        plan.title = "Plan tomorrow"
        plan.body = "Two minutes with your coach now means no blank moments on the gym floor."
        var comps = DateComponents()
        comps.hour = 21
        center.add(UNNotificationRequest(identifier: "plan.evening", content: plan,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
    }

    /// The coach's regular check-ins: daily how-do-you-feel, weekly measurements, monthly photos.
    static func scheduleChecks(profile: UserProfile) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["check.daily", "check.weekly", "check.monthly", "check.coach"])

        let coach = UNMutableNotificationContent()
        coach.title = "Weekly check-in"
        coach.body = "Two minutes with your coach: how the week went and next week's focus."
        coach.sound = .default
        center.add(UNNotificationRequest(identifier: "check.coach", content: coach,
            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 18, minute: 0, weekday: 1), repeats: true)))

        let daily = UNMutableNotificationContent()
        daily.title = "Morning check-in"
        daily.body = "How did you sleep? Any soreness? 20 seconds and your coach adjusts today's plan."
        daily.sound = .default
        center.add(UNNotificationRequest(identifier: "check.daily", content: daily,
            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: profile.checkInHour, minute: 0), repeats: true)))

        let weekly = UNMutableNotificationContent()
        weekly.title = "Weekly body check"
        weekly.body = "Step on the scale and grab the tape: weight, waist, arms. Your coach compares it with last week."
        weekly.sound = .default
        center.add(UNNotificationRequest(identifier: "check.weekly", content: weekly,
            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: profile.checkInHour, minute: 15, weekday: profile.measureWeekday), repeats: true)))

        let monthly = UNMutableNotificationContent()
        monthly.title = "Progress photo day"
        monthly.body = "Front, side, back. Same spot, same light. Future you will thank you."
        monthly.sound = .default
        center.add(UNNotificationRequest(identifier: "check.monthly", content: monthly,
            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(day: profile.photoDayOfMonth, hour: profile.checkInHour, minute: 30), repeats: true)))
    }

    /// Fallback when AlarmKit alarms aren't allowed: a time-sensitive notification before the workout.
    static func scheduleWorkout(_ session: WorkoutSession, at fireDate: Date? = nil) {
        let id = workoutID(session)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let fire = fireDate ?? session.date.addingTimeInterval(-3600)
        guard fire > .now else { return }
        let content = UNMutableNotificationContent()
        let minutes = Int(session.date.timeIntervalSince(fire) / 60)
        content.title = minutes >= 5 ? "\(session.title) in \(minutes) min" : "\(session.title) now"
        content.body = "\(session.exercises.count) exercises, about \(session.totalSets) sets. Your plan is ready."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    static func cancelWorkout(_ session: WorkoutSession) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [workoutID(session)])
    }

    private static func workoutID(_ session: WorkoutSession) -> String {
        "workout.\(Int((session.createdAt ?? session.date).timeIntervalSince1970))"
    }

    static func restDone(in seconds: Int, next: String) {
        let content = UNMutableNotificationContent()
        content.title = "Rest over"
        content.body = "Up next: \(next)"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(seconds, 1)), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "rest", content: content, trigger: trigger))
    }

    static func cancelRest() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
    }
}

/// Shows notifications while the app is open (rest timer when the phone is in hand).
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}
