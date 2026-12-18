import SwiftUI
import SwiftData
import UserNotifications

@main
struct KoachApp: App {
    @State private var settings = AISettings()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .tint(Theme.accent)
        }
        .modelContainer(for: [
            WorkoutSession.self,
            ExerciseEntry.self,
            SetEntry.self,
            BodyCheckIn.self,
            FoodEntry.self,
            BodyMeasurement.self,
        ])
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @State private var selection: AppTab = .today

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
    }
}

enum AppTab: Hashable { case today, plan, train, food, me }
