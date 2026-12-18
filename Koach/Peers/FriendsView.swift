import SwiftUI
import SwiftData

struct FriendsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query(sort: \Friend.updatedAt, order: .reverse) private var friends: [Friend]
    @State private var profile = ProfileStore.load()
    @State private var showNearby = false
    @AppStorage(CardPrivacy.historyKey) private var shareHistory = true
    @AppStorage(CardPrivacy.caloriesKey) private var shareCalories = true
    @AppStorage(CardPrivacy.routineKey) private var shareRoutine = true
    @AppStorage(CardPrivacy.weightsKey) private var shareWeights = false

    private var myCard: FriendCard { FriendCardBuilder.make(sessions: sessions, food: food, profile: profile) }

    private struct Row: Identifiable {
        var id: String
        var name: String
        var score: Int
        var rank: String
        var weekStreak: Int
        var isMe: Bool
        var friend: Friend?
    }

    private var leaderboard: [Row] {
        let me = myCard
        var rows = [Row(id: me.id, name: "You", score: me.score, rank: me.rank, weekStreak: me.weekStreak, isMe: true)]
        for f in friends {
            guard let c = f.card else { continue }
            rows.append(Row(id: c.id, name: c.name, score: c.score, rank: c.rank, weekStreak: c.weekStreak, isMe: false, friend: f))
        }
        return rows.sorted { $0.score > $1.score }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Button { showNearby = true } label: {
                        Label("Swap nearby", systemImage: "antenna.radiowaves.left.and.right").frame(maxWidth: .infinity)
                    }
                    .primaryButton()
                    ShareLink(item: FriendCardFile(card: myCard),
                              preview: SharePreview("\(myCard.name)'s Koach card", image: Image(systemName: "person.crop.rectangle.stack"))) {
                        Label("AirDrop", systemImage: "airplayaudio").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .buttonStyle(.borderless)
            } footer: {
                Text("Swap cards in person: both open Friends and tap Swap nearby, or AirDrop your card. No accounts and no servers; friends' cards stay on this phone and refresh each time you swap.")
            }

            Section("Leaderboard") {
                if friends.isEmpty {
                    Text("Swap cards with a gym friend to compare discipline scores.").foregroundStyle(.secondary)
                }
                ForEach(Array(leaderboard.enumerated()), id: \.element.id) { i, row in
                    let content = HStack {
                        Text("\(i + 1)").font(.headline.monospacedDigit()).frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(row.name).font(.headline).foregroundStyle(row.isMe ? Theme.accent : .primary)
                            Text("\(row.rank) · \(row.weekStreak) week streak").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(row.score)").font(.title3.bold().monospacedDigit())
                    }
                    if let f = row.friend {
                        NavigationLink { FriendDetailView(friend: f) } label: { content }
                    } else {
                        content
                    }
                }
                .onDelete { idx in
                    let rows = leaderboard
                    for i in idx { if let f = rows[i].friend { context.delete(f) } }
                }
            }

            Section {
                Toggle("Recent workouts", isOn: $shareHistory)
                Toggle("Calories burned and eaten", isOn: $shareCalories)
                Toggle("My latest routine", isOn: $shareRoutine)
                if shareRoutine { Toggle("Include my weights", isOn: $shareWeights) }
            } header: {
                Text("What my card shares")
            } footer: {
                Text("Always shared: your name, discipline score and rank, badges and streaks.")
            }
        }
        .navigationTitle("Friends")
        .sheet(isPresented: $showNearby) { NearbySwapView(card: myCard) }
        .onAppear { profile = ProfileStore.load() }
    }
}

// MARK: - Nearby swap

struct NearbySwapView: View {
    let card: FriendCard
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var exchange: NearbyExchange?

    var body: some View {
        NavigationStack {
            List {
                if let exchange {
                    Section {
                        switch exchange.state {
                        case .idle, .searching:
                            Label("Looking for Koach users nearby…", systemImage: "dot.radiowaves.left.and.right")
                                .symbolEffect(.variableColor.iterative)
                        case let .connecting(name):
                            Label("Swapping with \(name)…", systemImage: "arrow.left.arrow.right")
                        case let .swapped(name):
                            Label("Swapped with \(name)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case let .failed(message):
                            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    } footer: {
                        Text("Your friend opens Friends → Swap nearby too. Keep both phones unlocked and close together.")
                    }
                    Section("Nearby") {
                        if exchange.peers.isEmpty { Text("Nobody yet").foregroundStyle(.secondary) }
                        ForEach(exchange.peers) { peer in
                            Button { exchange.invite(peer) } label: {
                                Label("Swap with \(peer.name)", systemImage: "person.crop.circle.badge.plus")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Swap nearby")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Swap cards with \(exchange?.invitingName ?? "a friend")?",
                   isPresented: Binding(get: { exchange?.invitingName != nil }, set: { if !$0 { exchange?.answerInvitation(false) } })) {
                Button("Swap") { exchange?.answerInvitation(true) }
                Button("Not now", role: .cancel) { exchange?.answerInvitation(false) }
            }
            .onAppear {
                let x = NearbyExchange(displayName: card.name)
                if let data = try? card.encoded() { x.start(card: data) }
                exchange = x
            }
            .onDisappear { exchange?.stop() }
            .onChange(of: exchange?.received.count ?? 0) { _, _ in
                guard let x = exchange, !x.received.isEmpty else { return }
                for data in x.received {
                    if let name = try? FriendStore.upsert(data, in: context) {
                        Celebrations.shared.celebrate("Swapped with \(name)", subtitle: "Their card is on your leaderboard.",
                                                      symbol: "person.2.fill")
                    }
                }
                x.received.removeAll()
            }
        }
    }
}

// MARK: - A friend's card

struct FriendDetailView: View {
    let friend: Friend
    @Environment(\.modelContext) private var context
    @State private var copied = false

    var body: some View {
        if let c = friend.card {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.name).font(.title2.bold())
                            Text(c.rank).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Text("\(c.score)").font(.system(size: 36, weight: .heavy, design: .rounded).monospacedDigit())
                    }
                    LabeledContent("Sessions, last 30 days", value: "\(c.sessions30)")
                    LabeledContent("Week streak", value: "\(c.weekStreak)")
                    LabeledContent("Clean days", value: "\(c.cleanStreak)")
                    if let kcal = c.caloriesBurned7d { LabeledContent("Burned in training, 7 days", value: "\(kcal) kcal") }
                    if let kcal = c.caloriesEatenAvg7d { LabeledContent("Eats per day", value: "\(kcal) kcal") }
                    Text("Card from \(c.updatedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                }
                if !c.badges.isEmpty {
                    Section("Badges") { Text(c.badges.joined(separator: " · ")).font(.callout) }
                }
                if let recent = c.recent, !recent.isEmpty {
                    Section("Recent workouts") {
                        ForEach(recent, id: \.self) { s in
                            VStack(alignment: .leading) {
                                Text(s.title).font(.headline)
                                Text([s.date.formatted(date: .abbreviated, time: .omitted), "\(s.sets) sets",
                                      s.minutes.map { "\($0) min" }, s.calories.map { "\($0) kcal" }]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let r = c.routine {
                    Section {
                        ForEach(r.exercises, id: \.self) { e in
                            HStack {
                                Text(e.name)
                                Spacer()
                                Text("\(e.sets) × \(e.targetReps)" + (e.weight.map { " @ \($0.clean) \(c.unit)" } ?? ""))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            let profile = ProfileStore.load()
                            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
                            let date = Calendar.current.date(bySettingHour: profile.sessionHour, minute: profile.sessionMinute, second: 0, of: tomorrow) ?? tomorrow
                            _ = r.asPlan(from: c.name).makeSession(on: date, in: context)
                            copied = true
                            Haptics.success()
                        } label: {
                            Label(copied ? "Added to tomorrow as a draft" : "Copy to my plan", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .disabled(copied)
                    } header: {
                        Text("Routine: \(r.title)")
                    } footer: {
                        Text("Lands in Plan as a draft for tomorrow, so you can refine it with Koach before you accept it.")
                    }
                }
            }
            .navigationTitle(c.name)
        } else {
            ContentUnavailableView("Card can't be read", systemImage: "exclamationmark.triangle")
        }
    }
}
