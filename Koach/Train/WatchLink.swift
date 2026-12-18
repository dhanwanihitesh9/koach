import Foundation
import SwiftData
import WatchConnectivity

/// The iPhone end of the Apple Watch link: sends the active session to the Watch and
/// applies sets ticked off there.
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    private var container: ModelContainer?
    private var lastSent: Data?

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends the session the Train tab would show, or clears the Watch when there is none.
    func push() {
        guard let context = container?.mainContext,
              WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let data = Self.activeSession(context).flatMap { try? JSONEncoder().encode(Self.payload($0)) } ?? Data()
        guard data != lastSent else { return }
        lastSent = data
        try? WCSession.default.updateApplicationContext([WatchMessage.workout: data])
        if WCSession.default.isReachable {
            WCSession.default.sendMessage([WatchMessage.workout: data], replyHandler: nil, errorHandler: nil)
        }
    }

    static func activeSession(_ context: ModelContext) -> WorkoutSession? {
        let all = (try? context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        return all.first { $0.status == .inProgress }
            ?? all.first { $0.status == .locked && Calendar.current.isDateInToday($0.date) }
    }

    static func key(_ s: WorkoutSession) -> String { String(Int(s.date.timeIntervalSince1970)) }

    static func payload(_ s: WorkoutSession) -> WatchWorkout {
        let unit = ProfileStore.load().unit
        return WatchWorkout(
            key: key(s), title: s.title, status: s.statusRaw, unit: unit.rawValue,
            exercises: s.orderedExercises.map { e in
                var working = 0
                return .init(id: "\(e.order)", name: e.name, tempo: e.tempo, superset: e.supersetGroup,
                             sets: e.orderedSets.map { set in
                                 if !set.isWarmup { working += 1 }
                                 return .init(id: "\(e.order)-\(set.index)",
                                              label: set.isWarmup ? "Warm-up" : "Set \(working)",
                                              reps: set.reps, weight: set.weight, toFailure: set.toFailure,
                                              isWarmup: set.isWarmup, done: set.done,
                                              restSeconds: set.restSeconds ?? (set.isWarmup ? 60 : e.restSeconds))
                             })
            })
    }

    /// Applies one action from the Watch to the matching session.
    private func apply(_ message: [String: Any]) {
        guard let context = container?.mainContext,
              let action = message[WatchMessage.action] as? String,
              let key = message[WatchMessage.key] as? String else { return }
        let all = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        guard let session = all.first(where: { Self.key($0) == key }) else { return }
        switch action {
        case "start":
            if session.status == .locked {
                WorkoutAlarms.cancel(session)
                session.status = .inProgress
                session.startedAt = .now
            }
        case "done", "undo":
            guard let id = message[WatchMessage.setID] as? String,
                  let set = session.allSets.first(where: { "\($0.exercise?.order ?? -1)-\($0.index)" == id }) else { break }
            if session.status == .locked { session.status = .inProgress; session.startedAt = .now }
            if action == "done" {
                if let reps = message[WatchMessage.reps] as? Int { set.reps = reps }
                if let weight = message[WatchMessage.weight] as? Double { set.weight = weight }
                set.done = true
                set.completedAt = .now
            } else {
                set.done = false
                set.completedAt = nil
            }
        default: break
        }
        try? context.save()
        WidgetSync.refresh(context)
        push()
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.lastSent = nil; self.push() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in if session.isReachable { self.lastSent = nil; self.push() } }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.lastSent = nil; self.push() }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let copy = Self.sendable(message)
        Task { @MainActor in self.apply(copy.value) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let copy = Self.sendable(userInfo)
        Task { @MainActor in self.apply(copy.value) }
    }

    private struct Box: @unchecked Sendable { let value: [String: Any] }
    nonisolated private static func sendable(_ d: [String: Any]) -> Box { Box(value: d) }
}
