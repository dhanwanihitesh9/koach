import SwiftUI
import SwiftData
import UIKit

// MARK: - Nutritionist chat

struct NutritionChatView: View {
    let day: Date
    @Environment(AISettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \BodyCheckIn.date, order: .reverse) private var checkIns: [BodyCheckIn]
    @State private var turns: [ChatTurn] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?
    @State private var savedPlan: String?

    private var session: WorkoutSession? {
        sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.status != .skipped && $0.status != .planned }
    }

    private let starters = ["Plan my meals for the rest of today", "High-protein vegetarian dinner ideas",
                            "What should I eat before my workout?", "I'm eating out tonight, what should I order?"]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if turns.isEmpty {
                            CoachBubble(text: "I'm your nutritionist. I know today's training and what you've eaten. Ask for a meal plan or anything about food.")
                            ForEach(starters, id: \.self) { s in
                                Button(s) { draft = s; Task { await send() } }.buttonStyle(.bordered)
                            }
                        }
                        ForEach(Array(turns.enumerated()), id: \.offset) { i, turn in
                            if turn.fromCoach {
                                VStack(alignment: .leading, spacing: 8) {
                                    CoachBubble(text: turn.text)
                                    Button { NutritionChatStore.savePlan(turn.text, day: day); savedPlan = turn.text; Haptics.success() } label: {
                                        Label(savedPlan == turn.text ? "Saved as today's plan" : "Use as today's meal plan",
                                              systemImage: savedPlan == turn.text ? "checkmark.circle.fill" : "pin")
                                    }
                                    .font(.caption.bold())
                                }
                                .id(i)
                            } else {
                                Text(turn.text).padding(12)
                                    .background(Theme.accent.opacity(0.15), in: .rect(cornerRadius: 16))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .id(i)
                            }
                        }
                        if sending { LoadingCoach(text: "Nutritionist is thinking…") }
                        if let error { ErrorCard(message: error) }
                    }
                    .padding()
                }
                .onChange(of: turns.count) { _, n in withAnimation { proxy.scrollTo(n - 1, anchor: .top) } }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Ask your nutritionist", text: $draft, axis: .vertical).lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button { Task { await send() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || sending || !settings.isConfigured)
                }
                .padding()
                .background(.bar)
            }
            .aiConsentGate()
            .navigationTitle("Nutritionist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    if !turns.isEmpty {
                        Button("Clear") { turns = []; NutritionChatStore.save([], day: day) }
                    }
                }
            }
            .onAppear {
                turns = NutritionChatStore.load(day)
                savedPlan = NutritionChatStore.plan(day)
            }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        sending = true
        defer { sending = false }
        let coach = CoachService(settings: settings)
        let readiness = DailyReadiness.compute(health: HealthService.shared.snapshot, checkIn: checkIns.first, profile: ProfileStore.load())
        let context = coach.nutritionContext(day: day, food: food, session: session, readiness: readiness)
        do {
            let reply = try await coach.nutritionChat(history: turns, message: text, context: context)
            turns.append(ChatTurn(fromCoach: false, text: text))
            turns.append(ChatTurn(fromCoach: true, text: reply))
            NutritionChatStore.save(turns, day: day)
            error = nil
        } catch {
            draft = text
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Gaps card

struct NutrientGapsSection: View {
    let day: Date
    var food: [FoodEntry]
    var sessions: [WorkoutSession]
    @Environment(AISettings.self) private var settings
    @State private var aiGaps: [NutrientGap] = []
    @State private var loading = false
    @State private var error: String?

    private var session: WorkoutSession? {
        sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.status != .skipped && $0.status != .planned }
    }
    private var localGaps: [NutrientGap] {
        NutritionCheck.gaps(day: day, food: food, session: session, profile: ProfileStore.load())
    }

    var body: some View {
        Section {
            let gaps = localGaps
            if gaps.isEmpty && aiGaps.isEmpty {
                Label("No gaps so far today. Nice work.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            ForEach(gaps + aiGaps) { GapRow(gap: $0) }
            Button { Task { await findGaps() } } label: {
                Label(loading ? "Checking your week…" : "Check my week for missing nutrients", systemImage: "sparkles")
            }
            .disabled(loading || !settings.isConfigured)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        } header: {
            Text(session.map { "Gaps · training day (\($0.title))" } ?? "Gaps · rest day")
        }
        .onAppear {
            if let data = UserDefaults.standard.data(forKey: NutritionChatStore.gapsKey),
               let saved = try? JSONDecoder().decode([NutrientGap].self, from: data) { aiGaps = saved }
        }
    }

    private func findGaps() async {
        loading = true
        defer { loading = false }
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        do {
            aiGaps = try await CoachService(settings: settings).nutrientGaps(
                food: food.filter { $0.date > weekAgo }, sessions: sessions.filter { $0.date > weekAgo })
            UserDefaults.standard.set(try? JSONEncoder().encode(aiGaps), forKey: NutritionChatStore.gapsKey)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct GapRow: View {
    var gap: NutrientGap
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(gap.nutrient, systemImage: gap.urgent == true ? "exclamationmark.circle.fill" : "circle.dashed")
                .font(.subheadline.bold())
                .foregroundStyle(gap.urgent == true ? .orange : Theme.accent2)
            Text(gap.why).font(.caption).foregroundStyle(.secondary)
            Text(gap.fix).font(.callout)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Edit a logged food

struct FoodEditView: View {
    @Bindable var item: FoodEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let data = item.photo, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 200).clipShape(.rect(cornerRadius: 12))
                }
                TextField("Name", text: $item.name)
                Picker("Meal", selection: Binding(get: { item.meal }, set: { item.mealRaw = $0.rawValue })) {
                    ForEach(MealType.allCases) { Text($0.label).tag($0) }
                }
                DatePicker("Time", selection: $item.date)
                NumberRow(label: "Calories", value: $item.calories)
                NumberRow(label: "Protein (g)", value: $item.protein)
                NumberRow(label: "Carbs (g)", value: $item.carbs)
                NumberRow(label: "Fat (g)", value: $item.fat)
                NumberRow(label: "Fiber (g)", value: Binding(get: { item.fiber ?? 0 }, set: { item.fiber = $0 }))
                Section {
                    HStack {
                        Text("Portion")
                        Spacer()
                        ForEach([0.5, 0.75, 1.25, 1.5, 2.0], id: \.self) { f in
                            Button("×\(f.clean)") { scale(f) }.buttonStyle(.bordered).font(.caption)
                        }
                    }
                } footer: { Text("Scale every number if the portion was smaller or bigger than estimated.") }
            }
            .navigationTitle("Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func scale(_ f: Double) {
        item.calories = (item.calories * f).rounded()
        item.protein = (item.protein * f).rounded()
        item.carbs = (item.carbs * f).rounded()
        item.fat = (item.fat * f).rounded()
        if let fiber = item.fiber { item.fiber = (fiber * f).rounded() }
        Haptics.tap()
    }
}

struct NumberRow: View {
    var label: String
    @Binding var value: Double
    var body: some View {
        HStack {
            Text(label)
            TextField("0", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}

/// An estimate item the user can correct before logging.
struct EditableFood: Identifiable {
    var id = UUID()
    var name: String
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?

    init(_ i: FoodDTO.Item) {
        name = i.name; calories = i.calories; protein = i.protein; carbs = i.carbs; fat = i.fat; fiber = i.fiber
    }
}

// MARK: - Camera

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onClose: () -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onClose() }
    }
}
