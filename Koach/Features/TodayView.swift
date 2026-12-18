import SwiftUI
import SwiftData

struct TodayView: View {
    @Binding var selection: AppTab
    @Environment(AISettings.self) private var settings
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query(sort: \BodyCheckIn.date, order: .reverse) private var checkIns: [BodyCheckIn]
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var measurements: [BodyMeasurement]
    @State private var profile = ProfileStore.load()
    @State private var showCheckIn = false
    @State private var showSettings = false
    @State private var alarmFor: WorkoutSession?
    @State private var showWeekly = false
    @State private var report: String?
    @State private var reportLoading = false
    @State private var error: String?

    private var todaySession: WorkoutSession? {
        sessions.first { Calendar.current.isDateInToday($0.date) && $0.status != .skipped }
    }
    private var todayFood: [FoodEntry] { food.filter { Calendar.current.isDateInToday($0.date) } }
    private var eaten: Macros {
        todayFood.reduce(.zero) { Macros(calories: $0.calories + $1.calories, protein: $0.protein + $1.protein,
                                         carbs: $0.carbs + $1.carbs, fat: $0.fat + $1.fat) }
    }
    private var streak: Int { Stats.weekStreak(sessions) }
    /// Today's targets: lower carbs on a rest day, same as the Food tab.
    private var dayTargets: Macros { DayTargets.make(profile, training: todaySession.map { $0.status != .planned } ?? false).macros }
    private var health: HealthService { HealthService.shared }
    private var discipline: DisciplineReport { DisciplineEngine.compute(sessions: sessions, profile: profile) }
    private var readiness: DailyReadiness? {
        DailyReadiness.compute(health: health.snapshot, checkIn: checkIns.first, profile: profile)
    }
    private var thisWeekDone: Int {
        sessions.filter { $0.status == .completed && Calendar.current.isDate($0.date, equalTo: .now, toGranularity: .weekOfYear) }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    sessionCard
                    ReadinessCard(readiness: readiness, healthEnabled: health.enabled,
                                  onCheckIn: { showCheckIn = true },
                                  onConnectHealth: { Task { await health.requestAccess() } })
                    if WeeklyReviewStore.isDue {
                        Button { showWeekly = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.wave.2.fill").font(.title2).foregroundStyle(Theme.accent2)
                                VStack(alignment: .leading) {
                                    Text("Weekly check-in with your coach").font(.headline)
                                    Text("Review the week and set next week's focus.").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .card(tint: Theme.accent2)
                        }
                        .buttonStyle(.plain)
                    }
                    DisciplineCard(report: discipline)
                    HStack(spacing: 12) {
                        StatTile(title: "Week streak", value: "\(streak)", symbol: "flame.fill")
                        StatTile(title: "This week", value: "\(thisWeekDone)/\(profile.trainingDays.count)",
                                 symbol: "checkmark.seal.fill", color: Theme.accent2)
                    }
                    MuscleBalanceCard(sessions: sessions)
                    nutritionCard
                    checkInCard
                    reportCard
                    if let error { ErrorCard(message: error) }
                }
                .padding()
            }
            .background(backdrop)
            .navigationTitle(greeting)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showCheckIn) { CheckInView() }
            .sheet(isPresented: $showWeekly) { WeeklyCheckInView() }
            .sheet(item: $alarmFor) { s in WorkoutAlarmSheet(session: s) { selection = .plan; PlanJump.request(s.date) } }
            .sheet(isPresented: $showSettings, onDismiss: { profile = ProfileStore.load() }) { SettingsView() }
            .onAppear { profile = ProfileStore.load() }
            .task {
                await health.refresh()
                Celebrations.shared.checkBadges(discipline)
            }
            .refreshable { await health.refresh() }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        let part = h < 12 ? "Morning" : h < 18 ? "Afternoon" : "Evening"
        return profile.name.isEmpty ? "Good \(part.lowercased())" : "\(part), \(profile.name)"
    }

    private var backdrop: some View {
        LinearGradient(colors: [Theme.accent.opacity(0.18), .clear, Theme.accent2.opacity(0.12)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    @ViewBuilder private var sessionCard: some View {
        if let s = todaySession {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(s.status.label, systemImage: s.status == .completed ? "checkmark.circle.fill" : "lock.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.white.opacity(0.2), in: .capsule)
                    Spacer()
                    Text(s.date.formatted(date: .omitted, time: .shortened)).font(.caption.bold())
                }
                Text(s.title).font(.largeTitle.bold())
                Text(s.focus).font(.subheadline).opacity(0.9)
                HStack(spacing: 16) {
                    Label("\(s.exercises.count) exercises", systemImage: "dumbbell")
                    Label("\(s.totalSets) sets", systemImage: "square.stack.3d.up")
                }
                .font(.footnote)
                if s.status == .locked && s.date > .now {
                    Button { alarmFor = s } label: {
                        Label(s.alarmAccepted ? "You're going. Alarm options" : "Snooze, postpone or replan", systemImage: "alarm")
                    }
                    .font(.footnote.bold()).tint(.white)
                }
                if s.status == .completed {
                    ShareLink(item: ShareFormatter.result(s, unit: profile.unit)) {
                        Label("Share result", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered).tint(.white)
                } else if s.status == .planned {
                    Button("Review and lock in Plan") { selection = .plan }
                        .buttonStyle(.bordered).tint(.white)
                } else {
                    Button { selection = .train } label: {
                        Label(s.status == .inProgress ? "Resume session" : "Start session", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(Theme.accent)
                    .controlSize(.large)
                }
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.gradient, in: .rect(cornerRadius: 28))
            .shadow(color: Theme.accent.opacity(0.35), radius: 16, y: 8)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(isTrainingDay ? "Today is a training day" : "Rest day").font(.title2.bold())
                Text(isTrainingDay ? "Nothing is planned yet. Let your coach build today's session."
                                   : "Recover well: protein, sleep, a walk. Want to plan tomorrow?")
                    .foregroundStyle(.secondary)
                Button { selection = .plan } label: {
                    Label("Plan with coach", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .primaryButton().controlSize(.large)
            }
            .card()
        }
    }

    private var isTrainingDay: Bool {
        profile.trainingDays.contains(Calendar.current.component(.weekday, from: .now))
    }

    private var nutritionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Fuel").font(.headline)
                Spacer()
                Button("Log food") { selection = .food }.font(.subheadline.bold())
            }
            HStack(spacing: 16) {
                ZStack {
                    RingView(progress: eaten.calories / max(dayTargets.calories, 1))
                    VStack(spacing: 0) {
                        Text("\(Int(max(dayTargets.calories - eaten.calories, 0)))").font(.headline.monospacedDigit())
                        Text("kcal left").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, height: 96)
                VStack(spacing: 10) {
                    MacroBar(label: "Protein", value: eaten.protein, target: dayTargets.protein, color: Theme.protein)
                    MacroBar(label: "Carbs", value: eaten.carbs, target: dayTargets.carbs, color: Theme.carbs)
                    MacroBar(label: "Fat", value: eaten.fat, target: dayTargets.fat, color: Theme.fat)
                }
            }
            WaterRow(day: .now)
        }
        .card()
    }

    private var checkInCard: some View {
        let today = checkIns.first { Calendar.current.isDateInToday($0.date) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Body check-in", systemImage: "figure.stand").font(.headline)
                Spacer()
                Button(today == nil ? "Check in" : "Update") { showCheckIn = true }.font(.subheadline.bold())
            }
            let due = DueChecks(checkIns: checkIns, measurements: measurements, profile: profile)
            if due.weeklyMeasurements || due.monthlyPhotos {
                Button { selection = .me } label: {
                    Label(due.weeklyMeasurements && due.monthlyPhotos ? "Weekly measurements and monthly photos are due"
                          : due.weeklyMeasurements ? "Weekly measurements are due" : "Monthly progress photos are due",
                          systemImage: "ruler")
                        .font(.subheadline.bold())
                }
            }
            if let today {
                Text("Sleep \(today.sleepHours.clean) h · Soreness \(today.soreness)/5 · Energy \(today.energy)/5")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let fb = today.aiFeedback { Text(fb).font(.callout) }
            } else {
                Text("Tell your coach how you feel. Add a photo if you like; it shapes today's plan.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var reportCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Weekly progress report", systemImage: "doc.text.magnifyingglass").font(.headline)
            if reportLoading { ProgressView().frame(maxWidth: .infinity) }
            if let report {
                Text(report).font(.callout)
                ShareLink(item: "*\(AppInfo.name) weekly report*\n\n\(report)") {
                    Label("Share to WhatsApp or anywhere", systemImage: "square.and.arrow.up")
                }
            } else if !reportLoading {
                Button { Task { await makeReport() } } label: {
                    Label("Summarize my week", systemImage: "sparkles")
                }
                .disabled(!settings.isConfigured)
                if !settings.isConfigured {
                    Text("Add your AI key in Settings to unlock reports.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    private func makeReport() async {
        reportLoading = true
        defer { reportLoading = false }
        let weekAgo = Date.now.addingTimeInterval(-7 * 86400)
        do {
            report = try await CoachService(settings: settings).weeklyReport(
                sessions: sessions.filter { $0.date > weekAgo },
                food: food.filter { $0.date > weekAgo },
                checkIns: checkIns.filter { $0.date > weekAgo })
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

enum Stats {
    /// Consecutive weeks (including this one if it has a session) with at least one completed session.
    static func weekStreak(_ sessions: [WorkoutSession]) -> Int {
        let cal = Calendar.current
        let weeks = Set(sessions.filter { $0.status == .completed }.compactMap {
            cal.dateInterval(of: .weekOfYear, for: $0.date)?.start
        })
        guard var cursor = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        if !weeks.contains(cursor) { cursor = cal.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            cursor = cal.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor
        }
        return count
    }

    static func nextFocus(after sessions: [WorkoutSession], split: [String]) -> String {
        guard !split.isEmpty else { return "Full body" }
        let last = sessions.first { $0.status == .completed || $0.status == .locked || $0.status == .inProgress }
        guard let last, let i = split.firstIndex(where: { last.title.localizedCaseInsensitiveContains($0) || last.focus.localizedCaseInsensitiveContains($0) })
        else { return split[0] }
        return split[(i + 1) % split.count]
    }
}
