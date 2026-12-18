import SwiftUI

/// The athlete's full profile: what a coach knows after two years together.
struct ProfileEditor: View {
    @State private var profile = ProfileStore.load()
    @State private var saved = false

    var body: some View {
        Form {
            ProfileForm(profile: $profile, full: true)
            Section {
                TextField("Nothing yet. Your coach adds notes here after body assessments.", text: $profile.coachNotes, axis: .vertical)
                    .lineLimit(3...12)
            } header: {
                Text("What your coach knows about you")
            } footer: {
                Text("The AI coach reads this before every plan and updates it after each body assessment. Edit anything that's wrong.")
            }
            Section {
                Button {
                    ProfileStore.save(profile)
                    Task {
                        if await Reminders.requestPermission() {
                            Reminders.scheduleSessions(profile: profile)
                            Reminders.scheduleChecks(profile: profile)
                        }
                    }
                    Haptics.success()
                    withAnimation { saved = true }
                } label: {
                    Label(saved ? "Saved" : "Save profile and reminders", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .bold()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { profile = ProfileStore.load() }
        .onChange(of: profile) { _, _ in saved = false }
    }
}

struct ProfileForm: View {
    @Binding var profile: UserProfile
    var full = false
    private let weekdays = Calendar.current.shortWeekdaySymbols
    private let longWeekdays = Calendar.current.weekdaySymbols

    var body: some View {
        aboutSection
        goalSection
        trainingSection
        if full {
            backgroundSection
            healthSection
            nutritionSection
            checksSection
        }
        targetsSection
    }

    private var aboutSection: some View {
        Section("About you") {
            TextField("Name", text: $profile.name)
            Picker("Sex", selection: $profile.sex) { ForEach(Sex.allCases) { Text($0.label).tag($0) } }
            Stepper("Born in \(String(profile.birthYear)) (age \(profile.age))", value: $profile.birthYear,
                    in: 1940...Calendar.current.component(.year, from: .now) - 14)
            Picker("Units", selection: $profile.unit) { ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) } }
            numberRow("Height (cm)", $profile.heightCm)
            numberRow("Body weight (\(profile.unit.rawValue))", $profile.bodyweight)
            optionalNumberRow("Body fat (%)", $profile.bodyFatPercent)
            if full {
                TextField("Occupation", text: $profile.occupation)
                Picker("Daily activity", selection: $profile.activity) {
                    ForEach(ActivityLevel.allCases) { Text($0.label).tag($0) }
                }
            }
        }
    }

    private var goalSection: some View {
        Section("Goal") {
            Picker("Main goal", selection: $profile.goal) { ForEach(Goal.allCases) { Text($0.label).tag($0) } }
            if profile.goal == .other {
                TextField("Describe your goal", text: $profile.goalOther)
            }
            Picker("Experience", selection: $profile.experience) { ForEach(Experience.allCases) { Text($0.label).tag($0) } }
            NavigationLink {
                MultiPicker(title: "Other goals", options: Goal.allCases.filter { $0 != .other && $0 != profile.goal },
                            label: \.label, selection: $profile.secondaryGoals)
            } label: {
                LabeledContent("Other goals", value: profile.secondaryGoals.isEmpty ? "None" : profile.secondaryGoals.map(\.label).joined(separator: ", "))
            }
            NavigationLink {
                MultiPicker(title: "Muscles to bring up", options: Muscle.headline, label: \.label,
                            selection: Binding(get: { profile.laggingMuscles.compactMap(Muscle.init(rawValue:)) },
                                               set: { profile.laggingMuscles = $0.map(\.rawValue) }))
            } label: {
                LabeledContent("Muscles to bring up", value: profile.lagging.isEmpty ? "None" : "\(profile.lagging.count) chosen")
            }
            if full {
                optionalNumberRow("Target weight (\(profile.unit.rawValue))", $profile.targetWeight)
                Toggle("Target date", isOn: Binding(
                    get: { profile.targetDate != nil },
                    set: { profile.targetDate = $0 ? (Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now) : nil }))
                if profile.targetDate != nil {
                    DatePicker("By", selection: Binding(get: { profile.targetDate ?? .now }, set: { profile.targetDate = $0 }),
                               in: Date.now..., displayedComponents: .date)
                }
                TextField("In your words (e.g. visible abs by summer, 140 kg bench)", text: $profile.goalNotes, axis: .vertical)
                    .lineLimit(2...5)
            }
        }
    }

    private var trainingSection: some View {
        Section {
            HStack {
                ForEach(1...7, id: \.self) { d in
                    let on = profile.trainingDays.contains(d)
                    Text(String(weekdays[d - 1].prefix(2)))
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(on ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.secondary.opacity(0.15)), in: .circle)
                        .foregroundStyle(on ? .white : .primary)
                        .onTapGesture {
                            if on { profile.trainingDays.removeAll { $0 == d } } else { profile.trainingDays.append(d) }
                            Haptics.tap()
                        }
                }
            }
            DatePicker("Session time", selection: Binding(
                get: { Calendar.current.date(bySettingHour: profile.sessionHour, minute: profile.sessionMinute, second: 0, of: .now) ?? .now },
                set: { d in
                    profile.sessionHour = Calendar.current.component(.hour, from: d)
                    profile.sessionMinute = Calendar.current.component(.minute, from: d)
                }), displayedComponents: .hourAndMinute)
            Stepper("Session length: \(profile.sessionLengthMinutes) min", value: $profile.sessionLengthMinutes, in: 30...150, step: 5)
            Picker("Preferred split", selection: Binding(
                get: { SplitPreset.matching(profile.split) },
                set: { if $0 != .custom { profile.split = $0.days } })) {
                ForEach(SplitPreset.allCases) { Text($0.label).tag($0) }
            }
            TextField("Split days, comma separated", text: Binding(
                get: { profile.split.joined(separator: ", ") },
                set: { profile.split = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                .font(.callout)
            Stepper("Training block: \(profile.blockLengthWeeks - 1) weeks + 1 deload", value: $profile.blockLengthWeeks, in: 3...8)
            TextField("Training style", text: $profile.style, axis: .vertical).lineLimit(2...5)
        } header: {
            Text("Training schedule")
        } footer: {
            Text("Your split is a guideline: Koach plans around it, and you can change it any time. Training days and time drive your workout reminders.")
        }
    }

    private var backgroundSection: some View {
        Section("Training background") {
            Stepper("Lifting for \(profile.trainingYears.clean) years", value: $profile.trainingYears, in: 0...40, step: 0.5)
            TextField("Current lifts (e.g. Bench 90x5, Squat 120x5)", text: $profile.currentLifts, axis: .vertical)
            TextField("Equipment", text: $profile.equipment)
            TextField("Favourite exercises", text: $profile.favoriteExercises, axis: .vertical)
            TextField("Exercises to avoid", text: $profile.avoidExercises, axis: .vertical)
        }
    }

    private var healthSection: some View {
        Section {
            TextField("Injuries or niggles (e.g. left shoulder impingement 2024)", text: $profile.injuries, axis: .vertical)
            TextField("Medical notes the coach should respect", text: $profile.medicalNotes, axis: .vertical)
            Stepper("Sleep target: \(profile.sleepTargetHours.clean) h", value: $profile.sleepTargetHours, in: 5...10, step: 0.5)
            Stepper("Usual stress: \(profile.stressLevel)/5", value: $profile.stressLevel, in: 1...5)
        } header: {
            Text("Health")
        } footer: {
            Text("Stored only on this phone and shared with your AI provider when the coach plans. Not medical advice.")
        }
    }

    private var nutritionSection: some View {
        Section("Nutrition") {
            TextField("Diet (e.g. vegetarian, halal, no restrictions)", text: $profile.diet)
            TextField("Allergies or intolerances", text: $profile.allergies)
            TextField("Supplements (e.g. creatine 5 g, whey)", text: $profile.supplements)
            Stepper("Meals per day: \(profile.mealsPerDay)", value: $profile.mealsPerDay, in: 1...8)
            Stepper("Water: \(profile.waterTargetLiters.clean) L", value: $profile.waterTargetLiters, in: 1...6, step: 0.25)
        }
    }

    private var checksSection: some View {
        Section {
            DatePicker("Daily check-in", selection: Binding(
                get: { Calendar.current.date(bySettingHour: profile.checkInHour, minute: 0, second: 0, of: .now) ?? .now },
                set: { profile.checkInHour = Calendar.current.component(.hour, from: $0) }), displayedComponents: .hourAndMinute)
            Picker("Weekly measurements", selection: $profile.measureWeekday) {
                ForEach(1...7, id: \.self) { Text(longWeekdays[$0 - 1]).tag($0) }
            }
            Stepper("Progress photos: day \(profile.photoDayOfMonth) of each month", value: $profile.photoDayOfMonth, in: 1...28)
        } header: {
            Text("Regular checks")
        } footer: {
            Text("Like your coach's check-ins: a quick daily how-do-you-feel, weekly weight and tape measurements, and monthly photos.")
        }
    }

    private var targetsSection: some View {
        Section("Daily nutrition targets") {
            numberRow("Calories (kcal)", $profile.calorieTarget)
            numberRow("Protein (g)", $profile.proteinTarget)
            numberRow("Carbs (g)", $profile.carbTarget)
            numberRow("Fat (g)", $profile.fatTarget)
            Button("Recalculate from my stats") { profile.recomputeTargets() }
        }
    }

    private func numberRow(_ label: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(label)
            TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }

    private func optionalNumberRow(_ label: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(label)
            TextField("optional", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}

struct OnboardingView: View {
    var onDone: () -> Void
    @Environment(AISettings.self) private var settings
    @State private var profile = UserProfile()
    @State private var page = 0

    var body: some View {
        NavigationStack {
            Group {
                if page == 0 {
                    VStack(spacing: 24) {
                        Spacer()
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 96))
                            .foregroundStyle(Theme.gradient)
                            .symbolEffect(.bounce, options: .repeat(2))
                        Text(AppInfo.name).font(.system(size: 44, weight: .heavy, design: .rounded))
                        Text(AppInfo.tagline).font(.title3.bold())
                        Text("Your coach, in your pocket. Koach plans every workout from your history and muscle science, guides you set by set, reviews each session and keeps you disciplined.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        Spacer()
                        Button { withAnimation { page = 1 } } label: {
                            Text("Set up my profile").frame(maxWidth: .infinity)
                        }
                        .primaryButton().controlSize(.large).padding(.horizontal)
                    }
                    .padding()
                } else if page == 1 {
                    Form {
                        ProfileForm(profile: $profile, full: true)
                        Section {
                            Button("Next") {
                                profile.recomputeTargets()
                                ProfileStore.save(profile)
                                withAnimation { page = 2 }
                            }
                            .bold()
                        } footer: {
                            Text("Everything here can be changed later in the Me tab.")
                        }
                    }
                    .navigationTitle("About you")
                } else if page == 2 {
                    Form {
                        KeySetupView()
                        Section {
                            Button(settings.isConfigured ? "Next" : "Skip for now") { withAnimation { page = 3 } }.bold()
                        }
                    }
                    .navigationTitle("Your coach")
                } else {
                    Form {
                        HealthSetupSection()
                        Section {
                            ForEach(PrivacyText.points, id: \.self) { p in
                                Label(p.title, systemImage: p.symbol).font(.callout)
                            }
                        } header: {
                            Text("Your data")
                        } footer: {
                            Text(PrivacyText.disclaimer)
                        }
                        Section {
                            Button("Start training") {
                                Task {
                                    if await Reminders.requestPermission() {
                                        Reminders.scheduleSessions(profile: profile)
                                        Reminders.scheduleChecks(profile: profile)
                                    }
                                }
                                onDone()
                            }
                            .bold()
                        }
                    }
                    .navigationTitle("Health and privacy")
                }
            }
        }
    }
}

/// Simple multi-select list used for goals and muscles.
struct MultiPicker<T: Hashable>: View {
    let title: String
    let options: [T]
    let label: KeyPath<T, String>
    @Binding var selection: [T]

    var body: some View {
        List(options, id: \.self) { option in
            Button {
                if let i = selection.firstIndex(of: option) { selection.remove(at: i) } else { selection.append(option) }
                Haptics.tap()
            } label: {
                HStack {
                    Text(option[keyPath: label]).foregroundStyle(.primary)
                    Spacer()
                    if selection.contains(option) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
            }
        }
        .navigationTitle(title)
    }
}
