import SwiftUI
import SwiftData
import PhotosUI

struct FoodView: View {
    @Environment(\.modelContext) private var context
    @Environment(AISettings.self) private var settings
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var profile = ProfileStore.load()
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var showAdd = false
    @State private var aiText: String?
    @State private var aiTitle = ""
    @State private var loading = false
    @State private var mealRequest = ""
    @State private var error: String?

    private var dayFood: [FoodEntry] { food.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var eaten: Macros {
        dayFood.reduce(.zero) { Macros(calories: $0.calories + $1.calories, protein: $0.protein + $1.protein,
                                       carbs: $0.carbs + $1.carbs, fat: $0.fat + $1.fat) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dayPicker
                    totals
                }
                ForEach(MealType.allCases) { meal in
                    let items = dayFood.filter { $0.meal == meal }
                    if !items.isEmpty {
                        Section(meal.label) {
                            ForEach(items) { item in FoodRow(item: item) }
                                .onDelete { idx in for i in idx { context.delete(items[i]) } }
                        }
                    }
                }
                Section("Coach") {
                    TextField("Meal plan wishes (veg, quick, high protein…)", text: $mealRequest)
                    Button { Task { await mealPlan() } } label: { Label("Plan my meals for today", systemImage: "list.clipboard") }
                    Button { Task { await insights() } } label: { Label("Am I hitting my goals? (14-day insights)", systemImage: "chart.bar.doc.horizontal") }
                    if loading { ProgressView() }
                    if let error { Text(error).foregroundStyle(.orange).font(.callout) }
                }
                .disabled(!settings.isConfigured || loading)
            }
            .navigationTitle("Food")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                }
            }
            .sheet(isPresented: $showAdd) { AddFoodView(day: day) }
            .sheet(isPresented: Binding(get: { aiText != nil }, set: { if !$0 { aiText = nil } })) {
                NavigationStack {
                    ScrollView { Text(aiText ?? "").padding().frame(maxWidth: .infinity, alignment: .leading) }
                        .navigationTitle(aiTitle)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                ShareLink(item: "*\(AppInfo.name) · \(aiTitle)*\n\n\(aiText ?? "")") { Image(systemName: "square.and.arrow.up") }
                            }
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { aiText = nil } }
                        }
                }
            }
            .onAppear { profile = ProfileStore.load() }
        }
    }

    private var dayPicker: some View {
        HStack {
            Button { day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(Calendar.current.isDateInToday(day) ? "Today" : day.formatted(date: .abbreviated, time: .omitted)).font(.headline)
            Spacer()
            Button { day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day } label: { Image(systemName: "chevron.right") }
                .disabled(Calendar.current.isDateInToday(day))
        }
        .buttonStyle(.borderless)
    }

    private var totals: some View {
        HStack(spacing: 16) {
            ZStack {
                RingView(progress: eaten.calories / max(profile.calorieTarget, 1), lineWidth: 10)
                VStack(spacing: 0) {
                    Text("\(Int(eaten.calories))").font(.headline.monospacedDigit())
                    Text("of \(Int(profile.calorieTarget))").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 88, height: 88)
            VStack(spacing: 8) {
                MacroBar(label: "Protein", value: eaten.protein, target: profile.proteinTarget, color: Theme.protein)
                MacroBar(label: "Carbs", value: eaten.carbs, target: profile.carbTarget, color: Theme.carbs)
                MacroBar(label: "Fat", value: eaten.fat, target: profile.fatTarget, color: Theme.fat)
            }
        }
        .padding(.vertical, 6)
    }

    private func mealPlan() async {
        loading = true; defer { loading = false }
        let today = sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.status != .skipped }
        do {
            aiText = try await CoachService(settings: settings).mealPlan(session: today, eaten: eaten, request: mealRequest)
            aiTitle = "Meal plan"
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func insights() async {
        loading = true; defer { loading = false }
        let since = Date.now.addingTimeInterval(-14 * 86400)
        do {
            aiText = try await CoachService(settings: settings).nutritionInsights(food: food.filter { $0.date > since })
            aiTitle = "Nutrition insights"
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct FoodRow: View {
    let item: FoodEntry
    var body: some View {
        HStack(spacing: 12) {
            if let data = item.photo, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.bold())
                Text("P \(Int(item.protein)) · C \(Int(item.carbs)) · F \(Int(item.fat))").font(.caption).foregroundStyle(.secondary)
                if let note = item.aiNote { Text(note).font(.caption2).foregroundStyle(Theme.accent) }
            }
            Spacer()
            Text("\(Int(item.calories)) kcal").font(.subheadline.monospacedDigit())
        }
    }
}

struct AddFoodView: View {
    let day: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AISettings.self) private var settings
    @State private var text = ""
    @State private var meal: MealType = .guessNow
    @State private var pickerItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var estimate: FoodDTO?
    @State private var loading = false
    @State private var error: String?
    // Manual entry
    @State private var name = ""
    @State private var kcal = 0.0
    @State private var protein = 0.0
    @State private var carbs = 0.0
    @State private var fat = 0.0

    var body: some View {
        NavigationStack {
            Form {
                Picker("Meal", selection: $meal) { ForEach(MealType.allCases) { Text($0.label).tag($0) } }
                Section("Describe or snap it") {
                    TextField("e.g. 2 rotis, dal, 150 g paneer, salad", text: $text, axis: .vertical).lineLimit(2...4)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(photo == nil ? "Add a photo" : "Change photo", systemImage: "camera.fill")
                    }
                    if let photo, let img = UIImage(data: photo) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 180).clipShape(.rect(cornerRadius: 12))
                    }
                    Button { Task { await estimateNow() } } label: {
                        Label(loading ? "Estimating…" : "Estimate with AI", systemImage: "sparkles")
                    }
                    .disabled(loading || (text.isEmpty && photo == nil) || !settings.isConfigured)
                    if let error { Text(error).foregroundStyle(.orange).font(.callout) }
                }
                if let estimate {
                    Section("Coach's estimate") {
                        ForEach(Array(estimate.items.enumerated()), id: \.offset) { _, i in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(i.name).font(.subheadline)
                                    Text("P \(Int(i.protein)) · C \(Int(i.carbs)) · F \(Int(i.fat))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(Int(i.calories)) kcal").monospacedDigit()
                            }
                        }
                        if let note = estimate.note { Text(note).font(.callout).foregroundStyle(Theme.accent) }
                        Button("Log these items") { logEstimate(estimate) }.bold()
                    }
                }
                Section("Or enter manually") {
                    TextField("Food name", text: $name)
                    numberField("Calories", $kcal)
                    numberField("Protein (g)", $protein)
                    numberField("Carbs (g)", $carbs)
                    numberField("Fat (g)", $fat)
                    Button("Log manually") {
                        context.insert(FoodEntry(date: entryDate, name: name, meal: meal, calories: kcal, protein: protein, carbs: carbs, fat: fat))
                        Haptics.success(); dismiss()
                    }
                    .disabled(name.isEmpty)
                }
            }
            .navigationTitle("Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: pickerItem) { _, item in
                Task { if let data = try? await item?.loadTransferable(type: Data.self) { photo = ImageTools.jpeg(data) } }
            }
        }
    }

    private var entryDate: Date {
        Calendar.current.isDateInToday(day) ? .now : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private func numberField(_ label: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(label)
            TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }

    private func estimateNow() async {
        loading = true; defer { loading = false }
        do {
            estimate = try await CoachService(settings: settings).estimateFood(text: text, photo: photo)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func logEstimate(_ e: FoodDTO) {
        for (n, i) in e.items.enumerated() {
            context.insert(FoodEntry(date: entryDate, name: i.name, meal: meal, calories: i.calories, protein: i.protein,
                                     carbs: i.carbs, fat: i.fat, photo: n == 0 ? photo : nil, aiNote: n == 0 ? e.note : nil))
        }
        Haptics.success()
        dismiss()
    }
}

extension MealType {
    static var guessNow: MealType {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<11: .breakfast
        case 11..<15: .lunch
        case 15..<18: .snack
        default: .dinner
        }
    }
}
