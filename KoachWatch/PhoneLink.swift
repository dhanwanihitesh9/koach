import Foundation
import Observation
import WatchConnectivity

/// The Watch end of the link: receives the session from the iPhone and sends ticked sets back.
@Observable
@MainActor
final class PhoneLink: NSObject {
    static let shared = PhoneLink()

    private(set) var workout: WatchWorkout?
    var reachable = false

    private static let cacheKey = "watch.workout"

    func activate() {
        if workout == nil, let data = UserDefaults.standard.data(forKey: Self.cacheKey) {
            workout = try? JSONDecoder().decode(WatchWorkout.self, from: data)
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    fileprivate func receive(_ data: Data) {
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        workout = data.isEmpty ? nil : try? JSONDecoder().decode(WatchWorkout.self, from: data)
    }

    func start() {
        guard let w = workout else { return }
        workout?.status = "inProgress"
        send([WatchMessage.action: "start", WatchMessage.key: w.key])
    }

    /// Marks a set done here straight away, then tells the iPhone.
    func complete(_ setID: String, reps: Int, weight: Double) {
        guard let w = workout else { return }
        update(setID) { $0.done = true; $0.reps = reps; $0.weight = weight }
        if workout?.status == "locked" { workout?.status = "inProgress" }
        send([WatchMessage.action: "done", WatchMessage.key: w.key, WatchMessage.setID: setID,
              WatchMessage.reps: reps, WatchMessage.weight: weight])
    }

    func undo(_ setID: String) {
        guard let w = workout else { return }
        update(setID) { $0.done = false }
        send([WatchMessage.action: "undo", WatchMessage.key: w.key, WatchMessage.setID: setID])
    }

    private func update(_ setID: String, _ change: (inout WatchWorkout.Set) -> Void) {
        guard var w = workout else { return }
        for i in w.exercises.indices {
            if let j = w.exercises[i].sets.firstIndex(where: { $0.id == setID }) { change(&w.exercises[i].sets[j]) }
        }
        workout = w
        if let data = try? JSONEncoder().encode(w) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
    }

    /// Sends now when the iPhone is reachable, otherwise queues it to arrive later.
    private func send(_ message: [String: Any]) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in session.transferUserInfo(message) }
        } else {
            session.transferUserInfo(message)
        }
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchMessage.workout] as? Data
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if let data { self.receive(data) }
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.reachable = reachable }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[WatchMessage.workout] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchMessage.workout] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }
}
