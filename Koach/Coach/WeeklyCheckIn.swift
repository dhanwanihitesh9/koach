import SwiftUI
import SwiftData

/// The Sunday chat with the coach: review the week, agree next week's focus.
struct WeeklyReview: Codable {
    var weekStart: Date
    var review: String
    var focus: [String]
    var chat: [ChatTurn] = []
}

enum WeeklyReviewStore {
    static func weekStart(_ date: Date = .now) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? Calendar.current.startOfDay(for: date)
    }
    private static func key(_ start: Date) -> String { "weekly.review.\(Int(start.timeIntervalSince1970))" }

    static func load(_ start: Date) -> WeeklyReview? {
        UserDefaults.standard.data(forKey: key(start)).flatMap { try? JSONDecoder().decode(WeeklyReview.self, from: $0) }
    }
    static func save(_ r: WeeklyReview) {
        UserDefaults.standard.set(try? JSONEncoder().encode(r), forKey: key(r.weekStart))
    }

    /// Due from Saturday until Monday when this week has no review yet.
    static var isDue: Bool {
        let weekday = Calendar.current.component(.weekday, from: .now)
        let reviewWeek = weekday == 2 ? weekStart(.now.addingTimeInterval(-86_400)) : weekStart()
        return [7, 1, 2].contains(weekday) && load(reviewWeek) == nil
    }
}

extension CoachService {
    struct WeeklyDTO: Codable { var review: String; var focus: [String] }

    func weeklyFacts(sessions: [WorkoutSession], food: [FoodEntry], checkIns: [BodyCheckIn],
                     discipline: DisciplineReport, injuries: [InjuryEntry], weekStart: Date) -> String {
        let end = weekStart.addingTimeInterval(7 * 86_400)
        let week = sessions.filter { $0.date >= weekStart && $0.date < end && $0.status != .planned }
        let volume = MuscleStats.volume(sessions, from: weekStart, to: end)
            .sorted { $0.value > $1.value }.map { "\($0.key.label) \($0.value.clean)" }.joined(separator: ", ")
        let meals = food.filter { $0.date >= weekStart && $0.date < end }
        let days = max(1, Set(meals.map { Calendar.current.startOfDay(for: $0.date) }).count)
        let kcal = meals.reduce(0) { $0 + $1.calories } / Double(days)
        let protein = meals.reduce(0) { $0 + $1.protein } / Double(days)
        let weekCheckIns = checkIns.filter { $0.date >= weekStart && $0.date < end }
        let points = discipline.events.filter { $0.date >= weekStart && $0.date < end }.reduce(0) { $0 + $1.points }
        return """
        Week of \(weekStart.formatted(date: .abbreviated, time: .omitted)).
        Sessions:
        \(week.isEmpty ? "none" : week.map(Self.describe).joined(separator: "\n"))
        Effective sets per muscle: \(volume.isEmpty ? "none" : volume)
        Food: \(meals.isEmpty ? "not logged" : "about \(Int(kcal)) kcal and \(Int(protein)) g protein a day over \(days) logged days")
        Check-ins: \(weekCheckIns.isEmpty ? "none" : weekCheckIns.map(Self.describe).joined(separator: "; "))
        Discipline: \(points >= 0 ? "+" : "")\(points) this week, score \(discipline.score) (\(discipline.rank.name))
        Injuries: \(InjuryRules.prompt(injuries))
        """
    }

    func weeklyCheckIn(facts: String) async throws -> WeeklyDTO {
        let prompt = """
        It's my weekly check-in with you, my coach. Here is my week:
        \(facts)
        In "review" (under 170 words, plain text, warm and honest like a coach on a Sunday call): what went well, \
        what slipped, what the numbers say about progress and recovery, and one question for me.
        In "focus": 2 to 4 short, specific goals for next week that the planner can follow \
        (e.g. "Bring rear delts up to 12 sets", "Protein at every meal", "Sleep by 11 on training nights").
        Return JSON: {"review": "...", "focus": ["..."]}
        """
        let reply = try await provider.complete(system: system("Run the weekly check-in."),
                                                messages: [AIMessage(role: .user, text: prompt)], json: true)
        return try Self.decode(WeeklyDTO.self, from: reply)
    }

    func weeklyChat(review: WeeklyReview, facts: String, message: String) async throws -> String {
        var messages = [AIMessage(role: .user, text: "My week:\n\(facts)"),
                        AIMessage(role: .assistant, text: review.review + "\n\nNext week's focus: " + review.focus.joined(separator: "; "))]
        for t in review.chat { messages.append(AIMessage(role: t.fromCoach ? .assistant : .user, text: t.text)) }
        messages.append(AIMessage(role: .user, text: message))
        return try await provider.complete(system: system("Continue the weekly check-in conversation. Keep it short. If we change next week's focus, say the new focus clearly."),
                                           messages: messages, json: false)
    }
}

struct WeeklyCheckInView: View {
    @Environment(AISettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query(sort: \BodyCheckIn.date, order: .reverse) private var checkIns: [BodyCheckIn]
    @Query(sort: \InjuryEntry.startDate, order: .reverse) private var injuries: [InjuryEntry]
    @State private var review: WeeklyReview?
    @State private var draft = ""
    @State private var loading = false
    @State private var error: String?
    @State private var focusSaved = false

    /// On Monday the check-in looks back at the week that just ended.
    private var weekStart: Date {
        Calendar.current.component(.weekday, from: .now) == 2
            ? WeeklyReviewStore.weekStart(.now.addingTimeInterval(-86_400)) : WeeklyReviewStore.weekStart()
    }

    private var facts: String {
        let profile = ProfileStore.load()
        return CoachService(settings: settings).weeklyFacts(
            sessions: sessions, food: food, checkIns: checkIns,
            discipline: DisciplineEngine.compute(sessions: sessions, profile: profile),
            injuries: injuries.filter(\.isActive), weekStart: weekStart)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let review {
                        CoachBubble(text: review.review)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Next week's focus").font(.headline)
                            ForEach(review.focus, id: \.self) { Label($0, systemImage: "target").font(.callout) }
                            Button {
                                var p = ProfileStore.load()
                                p.weeklyFocus = review.focus.joined(separator: "; ")
                                ProfileStore.save(p)
                                focusSaved = true
                                Haptics.success()
                            } label: {
                                Label(focusSaved ? "Your planner will follow this" : "Use this focus for next week's plans",
                                      systemImage: focusSaved ? "checkmark.circle.fill" : "arrow.right.circle")
                            }
                            .buttonStyle(.bordered)
                        }
                        .card()
                        ForEach(Array(review.chat.enumerated()), id: \.offset) { _, t in
                            if t.fromCoach { CoachBubble(text: t.text) } else {
                                Text(t.text).padding(12).background(Theme.accent.opacity(0.15), in: .rect(cornerRadius: 16))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    } else if !loading {
                        Text("Sit down with your coach for two minutes: how the week went and what to focus on next.")
                            .foregroundStyle(.secondary)
                        Button { Task { await start() } } label: {
                            Label("Start my weekly check-in", systemImage: "person.wave.2.fill").frame(maxWidth: .infinity)
                        }
                        .primaryButton().controlSize(.large).disabled(!settings.isConfigured)
                    }
                    if loading { LoadingCoach(text: "Koach is going over your week…") }
                    if let error { ErrorCard(message: error) }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                if review != nil {
                    HStack {
                        TextField("Reply to your coach", text: $draft, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
                        Button { Task { await reply() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || loading)
                    }
                    .padding().background(.bar)
                }
            }
            .aiConsentGate()
            .navigationTitle("Weekly check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { review = WeeklyReviewStore.load(weekStart) }
        }
    }

    private func start() async {
        loading = true
        defer { loading = false }
        do {
            let dto = try await CoachService(settings: settings).weeklyCheckIn(facts: facts)
            let r = WeeklyReview(weekStart: weekStart, review: dto.review, focus: dto.focus)
            WeeklyReviewStore.save(r)
            review = r
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func reply() async {
        guard var r = review else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        loading = true
        defer { loading = false }
        do {
            let answer = try await CoachService(settings: settings).weeklyChat(review: r, facts: facts, message: text)
            r.chat.append(ChatTurn(fromCoach: false, text: text))
            r.chat.append(ChatTurn(fromCoach: true, text: answer))
            WeeklyReviewStore.save(r)
            review = r
        } catch {
            draft = text
            self.error = error.localizedDescription
        }
    }
}
