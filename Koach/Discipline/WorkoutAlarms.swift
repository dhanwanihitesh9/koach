import Foundation
import SwiftUI
import AlarmKit
import AppIntents
import UserNotifications

/// Metadata carried with each workout alarm.
struct WorkoutAlarmMetadata: AlarmMetadata {
    var title: String
}

/// Workout alarms an hour before each scheduled session, through AlarmKit (iOS 26).
/// The alarm sounds even in Focus or silent mode. "I'm going" accepts it; "Options" opens Koach to
/// snooze, postpone or replan. Falls back to a time-sensitive notification when alarms aren't allowed.
@MainActor
enum WorkoutAlarms {
    static let leadTime: TimeInterval = 3600
    static let snoozeMinutes = 10

    static var authorized: Bool { AlarmManager.shared.authorizationState == .authorized }

    @discardableResult
    static func requestAuthorization() async -> Bool {
        switch AlarmManager.shared.authorizationState {
        case .authorized: return true
        case .denied: return false
        default: return ((try? await AlarmManager.shared.requestAuthorization()) ?? .denied) == .authorized
        }
    }

    /// Schedules (or re-schedules) the alarm for a session. `at` overrides the default one hour before.
    static func schedule(_ session: WorkoutSession, at fireDate: Date? = nil) async {
        cancel(session)
        let fire = fireDate ?? session.date.addingTimeInterval(-leadTime)
        guard fire > .now.addingTimeInterval(30) else { return }
        guard await requestAuthorization() else {
            Reminders.scheduleWorkout(session, at: fire)
            return
        }
        let id = UUID()
        let minutesBefore = Int(session.date.timeIntervalSince(fire) / 60)
        let title = minutesBefore >= 5 ? "\(session.title) in \(minutesBefore) min" : "\(session.title) now"
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            stopButton: AlarmButton(text: "I'm going", textColor: .white, systemImageName: "figure.strengthtraining.traditional"),
            secondaryButton: AlarmButton(text: "Options", textColor: .white, systemImageName: "clock.arrow.circlepath"),
            secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: WorkoutAlarmMetadata(title: session.title),
                                         tintColor: Theme.accent)
        let configuration = AlarmManager.AlarmConfiguration(
            countdownDuration: nil,
            schedule: .fixed(fire),
            attributes: attributes,
            stopIntent: AcceptWorkoutIntent(alarmID: id.uuidString),
            secondaryIntent: WorkoutAlarmOptionsIntent(alarmID: id.uuidString))
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
            session.alarmID = id.uuidString
        } catch {
            Reminders.scheduleWorkout(session, at: fire)
        }
    }

    static func cancel(_ session: WorkoutSession) {
        if let raw = session.alarmID, let id = UUID(uuidString: raw) {
            try? AlarmManager.shared.cancel(id: id)
        }
        session.alarmID = nil
        Reminders.cancelWorkout(session)
    }

    /// Snooze: ring again in 10 minutes. Costs 2 discipline points.
    static func snooze(_ session: WorkoutSession) async {
        session.snoozeCount += 1
        await schedule(session, at: .now.addingTimeInterval(TimeInterval(snoozeMinutes * 60)))
    }

    /// Postpone to a new time. Costs 5 discipline points.
    static func postpone(_ session: WorkoutSession, to date: Date) async {
        session.postponeCount += 1
        session.date = date
        let fire = date.addingTimeInterval(-leadTime)
        await schedule(session, at: fire > .now.addingTimeInterval(60) ? fire : date.addingTimeInterval(-5 * 60))
    }
}

// MARK: - What the alarm buttons did while Koach was closed

enum AlarmInbox {
    enum Action: String { case accepted, options }
    private static let key = "alarm.inbox"

    static func record(_ action: Action, alarmID: String) {
        var inbox = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        inbox[alarmID] = action.rawValue
        UserDefaults.standard.set(inbox, forKey: key)
    }

    /// Returns and clears everything recorded since the last call.
    static func drain() -> [String: Action] {
        let inbox = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        UserDefaults.standard.removeObject(forKey: key)
        return inbox.compactMapValues(Action.init(rawValue:))
    }
}

struct AcceptWorkoutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "I'm going"
    static let description = IntentDescription("Accept the upcoming workout.")

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init() { alarmID = "" }
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        AlarmInbox.record(.accepted, alarmID: alarmID)
        return .result()
    }
}

struct WorkoutAlarmOptionsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Workout options"
    static let description = IntentDescription("Open Koach to snooze, postpone or replan the workout.")
    static let openAppWhenRun = true

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init() { alarmID = "" }
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        AlarmInbox.record(.options, alarmID: alarmID)
        return .result()
    }
}

// MARK: - Options sheet

/// Shown when the alarm's Options button opens Koach, or from Today before a scheduled session.
struct WorkoutAlarmSheet: View {
    @Bindable var session: WorkoutSession
    var onReplan: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newTime = Date.now
    @State private var showPostpone = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Image(systemName: "alarm.fill").font(.system(size: 44)).foregroundStyle(Theme.gradient)
                    Text(session.title).font(.title.bold())
                    Text(session.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                }
                .padding(.top)
                Button {
                    session.alarmAccepted = true
                    Haptics.success()
                    dismiss()
                } label: { Label("I'm going", systemImage: "checkmark.seal.fill").frame(maxWidth: .infinity) }
                    .primaryButton().controlSize(.large)
                Button {
                    Task { await WorkoutAlarms.snooze(session); dismiss() }
                } label: { Label("Snooze \(WorkoutAlarms.snoozeMinutes) min (−2)", systemImage: "zzz").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large)
                Button { showPostpone.toggle() } label: {
                    Label("Postpone (−5)", systemImage: "calendar.badge.clock").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                if showPostpone {
                    DatePicker("New time", selection: $newTime, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    Button("Move workout") {
                        Task { await WorkoutAlarms.postpone(session, to: newTime); dismiss() }
                    }
                    .bold()
                }
                Button {
                    WorkoutAlarms.cancel(session)
                    session.status = .planned
                    onReplan()
                    dismiss()
                } label: { Label("Replan with Koach", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large)
                Text("Short on time or energy? Replan turns it back into a draft so the coach can shorten or swap it. Missing a scheduled workout costs 10 points, then 20, then 30.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
            }
            .padding()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { newTime = session.date.addingTimeInterval(3600) }
        }
        .presentationDetents([.large])
    }
}

/// Asks the Plan tab to open a given day (used by Replan).
@Observable
@MainActor
final class PlanJump {
    static let shared = PlanJump()
    var day: Date?

    static func request(_ date: Date) { shared.day = Calendar.current.startOfDay(for: date) }

    static func take() -> Date? {
        let d = shared.day
        if d != nil { shared.day = nil }
        return d
    }
}
