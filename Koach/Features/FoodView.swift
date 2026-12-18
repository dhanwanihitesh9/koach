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
    @State private var error: String?
    @State private var showChat = false
    @State private var editing: FoodEntry?
    @State private var lastEdited: FoodEntry?
    @State private var planVersion = 0

    private var dayFood: [FoodEntry] { food.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var targets: Macros {
        let training = sessions.contains { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.status != .skipped && $0.status != .planned }
        return DayTargets.make(profile, training: training).macros
    }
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
                    WaterRow(day: day)
                }
                ForEach(MealType.allCases) { meal in
                    let items = dayFood.filter { $0.meal == meal }
                    if !items.isEmpty {
                        Section(meal.label) {
                            ForEach(items) { item in
                                Button { editing = item } label: { FoodRow(item: item) }.buttonStyle(.plain)
                            }
                                .onDelete { idx in for i in idx { FoodHealthSync.remove(items[i]); context.delete(items[i]) } }
                        }
                    }
                }
                NutrientGapsSection(day: day, food: food, sessions: sessions)
                Section("Nutritionist") {
                    if let plan = NutritionChatStore.plan(day) {
                        DisclosureGroup {
                            Text(plan).font(.callout)
                            Button("Remove plan", role: .destructive) { NutritionChatStore.savePlan(nil, day: day); planVersion += 1 }
                        } label: { Label("Today's meal plan", systemImage: "pin.fill") }
                        .id(planVersion)
                    }
                    Button { showChat = true } label: {
                        Label("Chat with your nutritionist", systemImage: "bubble.left.and.text.bubble.right.fill")
                    }
                    Group {
                        Button { Task { await insights() } } label: { Label("Am I hitting my goals? (14-day insights)", systemImage: "chart.bar.doc.horizontal") }
                        if loading { ProgressView() }
                        if let error { Text(error).foregroundStyle(.orange).font(.callout) }
                    }
                    .disabled(loading)
                    if !settings.isConfigured {
                        Text("Add your AI key in Settings to chat with the nutritionist and estimate meals from photos.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!settings.isConfigured)
            }
            .navigationTitle("Food")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                }
            }
            .sheet(isPresented: $showAdd) { AddFoodView(day: day) }
            .sheet(isPresented: $showChat, onDismiss: { planVersion += 1 }) { NutritionChatView(day: day) }
            .sheet(item: $editing, onDismiss: { if let e = lastEdited { FoodHealthSync.update(e) } }) { item in
                FoodEditView(item: item).onAppear { lastEdited = item }
            }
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
                RingView(progress: eaten.calories / max(targets.calories, 1), lineWidth: 10)
                VStack(spacing: 0) {
                    Text("\(Int(eaten.calories))").font(.headline.monospacedDigit())
                    Text("of \(Int(targets.calories))").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 88, height: 88)
            VStack(spacing: 8) {
                MacroBar(label: "Protein", value: eaten.protein, target: targets.protein, color: Theme.protein)
                MacroBar(label: "Carbs", value: eaten.carbs, target: targets.carbs, color: Theme.carbs)
                MacroBar(label: "Fat", value: eaten.fat, target: targets.fat, color: Theme.fat)
            }
        }
        .padding(.vertical, 6)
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
    @State private var items: [EditableFood] = []
    @State private var showCamera = false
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
                    if CameraPicker.isAvailable {
                        Button { showCamera = true } label: { Label("Take a photo", systemImage: "camera.fill") }
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(photo == nil ? "Choose from library" : "Change photo", systemImage: "photo.on.rectangle")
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
                    Section {
                        ForEach($items) { $i in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    TextField("Food", text: $i.name).font(.subheadline.bold())
                                    Button(role: .destructive) { items.removeAll { $0.id == i.id } } label: {
                                        Image(systemName: "minus.circle.fill")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                HStack(spacing: 6) {
                                    miniField("kcal", $i.calories)
                                    miniField("P", $i.protein)
                                    miniField("C", $i.carbs)
                                    miniField("F", $i.fat)
                                }
                            }
                        }
                        Button { items.append(EditableFood(FoodDTO.Item(name: "", calories: 0, protein: 0, carbs: 0, fat: 0))) } label: {
                            Label("Add item", systemImage: "plus")
                        }
                        if let note = estimate.note { Text(note).font(.callout).foregroundStyle(Theme.accent) }
                        Button("Log \(items.count) item\(items.count == 1 ? "" : "s") · \(Int(items.reduce(0) { $0 + $1.calories })) kcal") { logEstimate(estimate) }
                            .bold()
                            .disabled(items.isEmpty)
                    } header: {
                        Text("Coach's estimate")
                    } footer: {
                        Text("Estimates from photos can be off. Fix names, portions or numbers before logging.")
                    }
                }
                Section("Or enter manually") {
                    TextField("Food name", text: $name)
                    numberField("Calories", $kcal)
                    numberField("Protein (g)", $protein)
                    numberField("Carbs (g)", $carbs)
                    numberField("Fat (g)", $fat)
                    Button("Log manually") {
                        let entry = FoodEntry(date: entryDate, name: name, meal: meal, calories: kcal, protein: protein, carbs: carbs, fat: fat)
                        context.insert(entry)
                        FoodHealthSync.save(entry)
                        Haptics.success(); dismiss()
                    }
                    .disabled(name.isEmpty)
                }
            }
            .aiConsentGate()
            .navigationTitle("Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: pickerItem) { _, item in
                Task { if let data = try? await item?.loadTransferable(type: Data.self) { photo = ImageTools.jpeg(data) } }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(onImage: { img in
                    if let data = img.jpegData(compressionQuality: 0.9) { photo = ImageTools.jpeg(data) }
                }, onClose: { showCamera = false })
                .ignoresSafeArea()
            }
        }
    }

    private var entryDate: Date {
        Calendar.current.isDateInToday(day) ? .now : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private func miniField(_ label: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            TextField("0", value: value, format: .number).keyboardType(.decimalPad)
                .font(.caption.monospacedDigit()).textFieldStyle(.roundedBorder)
        }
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
            let e = try await CoachService(settings: settings).estimateFood(text: text, photo: photo)
            items = e.items.map(EditableFood.init)
            estimate = e
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func logEstimate(_ e: FoodDTO) {
        for (n, i) in items.enumerated() {
            let entry = FoodEntry(date: entryDate, name: i.name.isEmpty ? "Food" : i.name, meal: meal, calories: i.calories,
                                  protein: i.protein, carbs: i.carbs, fat: i.fat, photo: n == 0 ? photo : nil, aiNote: n == 0 ? e.note : nil)
            entry.fiber = i.fiber
            context.insert(entry)
            FoodHealthSync.save(entry)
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
