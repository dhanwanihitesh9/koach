import SwiftUI
import SwiftData
import UserNotifications

@main
struct KoachApp: App {
    @State private var settings = AISettings()

    let container: ModelContainer = {
        do {
            return try ModelContainer(for:
                WorkoutSession.self,
                ExerciseEntry.self,
                SetEntry.self,
                BodyCheckIn.self,
                FoodEntry.self,
                BodyMeasurement.self,
                Friend.self,
                WaterEntry.self,
                InjuryEntry.self)
        } catch {
            fatalError("Could not open Koach's data store: \(error)")
        }
    }()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        WatchLink.shared.activate(container: container)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .tint(Theme.accent)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @State private var selection: AppTab = .today
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var alarmSession: WorkoutSession?
    @Environment(\.modelContext) private var context
    @Environment(AISettings.self) private var settings

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max.fill", value: AppTab.today) {
                TodayView(selection: $selection)
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlanView()
            }
            Tab("Train", systemImage: "dumbbell.fill", value: AppTab.train) {
                TrainView()
            }
            Tab("Food", systemImage: "fork.knife", value: AppTab.food) {
                FoodView()
            }
            Tab("Me", systemImage: "person.crop.circle", value: AppTab.me) {
                MeView()
            }
        }
        .sheet(isPresented: Binding(get: { !onboarded }, set: { if !$0 { onboarded = true } })) {
            OnboardingView { onboarded = true }
                .interactiveDismissDisabled()
        }
        .sheet(item: $alarmSession) { s in
            WorkoutAlarmSheet(session: s) { selection = .plan; PlanJump.request(s.date) }
        }
        .aiConsentGate()
        .task(id: onboarded) {
            if onboarded && !settings.apiKey.isEmpty && !settings.hasConsent { settings.consentPrompt = true }
        }
        .overlay { CelebrationOverlay() }
        .onOpenURL { url in
            if url.scheme == "koach" {
                switch url.host() {
                case "train": selection = .train
                case "food": selection = .food
                default: selection = .today
                }
                return
            }
            guard url.pathExtension.lowercased() == "koachcard" || url.isFileURL else { return }
            if let name = FriendStore.importFile(url, into: context) {
                Celebrations.shared.celebrate("\(name) added", subtitle: "Their card is on your Friends leaderboard.", symbol: "person.2.fill")
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { handleAlarmButtons() }
            if phase != .inactive { WidgetSync.refresh(context); WatchLink.shared.push() }
        }
    }

    /// Applies what the workout alarm's buttons did while Koach was closed.
    private func handleAlarmButtons() {
        for (id, action) in AlarmInbox.drain() {
            guard let s = sessions.first(where: { $0.alarmID == id }) else { continue }
            switch action {
            case .accepted:
                s.alarmAccepted = true
                selection = .today
            case .options:
                alarmSession = s
            }
        }
    }
}

enum AppTab: Hashable { case today, plan, train, food, me }
