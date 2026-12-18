import SwiftUI
import SwiftData
import Charts
import PhotosUI

/// Which regular checks are due, the way a coach would ask for them.
struct DueChecks {
    var dailyCheckIn: Bool
    var weeklyMeasurements: Bool
    var monthlyPhotos: Bool
    var any: Bool { dailyCheckIn || weeklyMeasurements || monthlyPhotos }

    init(checkIns: [BodyCheckIn], measurements: [BodyMeasurement], profile: UserProfile, now: Date = .now) {
        let cal = Calendar.current
        dailyCheckIn = !checkIns.contains { cal.isDateInToday($0.date) }
        let lastMeasure = measurements.first { $0.bodyweight != nil || $0.waistCm != nil }?.date
        weeklyMeasurements = lastMeasure.map { now.timeIntervalSince($0) > 6.5 * 86400 } ?? true
        let lastPhoto = measurements.first(where: \.hasPhotos)?.date
        monthlyPhotos = lastPhoto.map { now.timeIntervalSince($0) > 27 * 86400 } ?? true
    }
}

struct BodyView: View {
    @Environment(\.modelContext) private var context
    @Environment(AISettings.self) private var settings
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var measurements: [BodyMeasurement]
    @Query(sort: \BodyCheckIn.date, order: .reverse) private var checkIns: [BodyCheckIn]
    @State private var profile = ProfileStore.load()
    @State private var showAdd = false
    @State private var showCheckIn = false
    @State private var metric: Metric = .weight
    @State private var assessing = false
    @State private var error: String?

    enum Metric: String, CaseIterable, Identifiable {
        case weight = "Weight", waist = "Waist", bodyFat = "Body fat", arm = "Arm", chest = "Chest"
        var id: String { rawValue }
        func value(_ m: BodyMeasurement) -> Double? {
            switch self {
            case .weight: m.bodyweight
            case .waist: m.waistCm
            case .bodyFat: m.bodyFatPercent
            case .arm: m.armCm
            case .chest: m.chestCm
            }
        }
    }

    private var due: DueChecks { DueChecks(checkIns: checkIns, measurements: measurements, profile: profile) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                checksCard
                if let latest = measurements.first {
                    latestCard(latest)
                    trendCard
                    if measurements.contains(where: \.hasPhotos) { photoCompareCard }
                    assessmentCard(latest)
                } else {
                    ContentUnavailableView {
                        Label("No measurements yet", systemImage: "ruler")
                    } description: {
                        Text("Log your weight, a few tape measurements and photos. Your coach compares them every week.")
                    }
                }
                readinessCard
                historyCard
            }
            .padding()
        }
        .sheet(isPresented: $showAdd) { AddMeasurementView() }
        .sheet(isPresented: $showCheckIn) { CheckInView() }
        .onAppear { profile = ProfileStore.load() }
    }

    // MARK: Regular checks

    private var checksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Regular checks").font(.headline)
            NavigationLink { InjuryLogView() } label: {
                Label("Injuries and pain", systemImage: "bandage").font(.subheadline.bold())
            }
            checkRow("Daily check-in", detail: "Sleep, soreness, energy", done: !due.dailyCheckIn, symbol: "sun.max") { showCheckIn = true }
            checkRow("Weekly measurements", detail: "Weight and tape, every \(Calendar.current.weekdaySymbols[profile.measureWeekday - 1])",
                     done: !due.weeklyMeasurements, symbol: "ruler") { showAdd = true }
            checkRow("Monthly progress photos", detail: "Front, side, back on day \(profile.photoDayOfMonth)",
                     done: !due.monthlyPhotos, symbol: "camera") { showAdd = true }
        }
        .card()
    }

    private func checkRow(_ title: String, detail: String, done: Bool, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : symbol)
                    .font(.title3)
                    .foregroundStyle(done ? .green : Theme.accent)
                    .frame(width: 30)
                VStack(alignment: .leading) {
                    Text(title).font(.subheadline.bold())
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(done ? "Done" : "Due").font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((done ? Color.green : Theme.accent).opacity(0.15), in: .capsule)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Latest and trends

    private func latestCard(_ m: BodyMeasurement) -> some View {
        let previous = measurements.dropFirst().first
        let first = measurements.last
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Latest").font(.headline)
                Spacer()
                Text(m.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                stat("Weight", m.bodyweight, unit: profile.unit.rawValue, prev: previous?.bodyweight, start: first?.bodyweight)
                stat("Body fat", m.bodyFatPercent, unit: "%", prev: previous?.bodyFatPercent, start: first?.bodyFatPercent)
                stat("Waist", m.waistCm, unit: "cm", prev: previous?.waistCm, start: first?.waistCm)
                stat("Chest", m.chestCm, unit: "cm", prev: previous?.chestCm, start: first?.chestCm)
                stat("Arm", m.armCm, unit: "cm", prev: previous?.armCm, start: first?.armCm)
                stat("Thigh", m.thighCm, unit: "cm", prev: previous?.thighCm, start: first?.thighCm)
            }
            Button { showAdd = true } label: { Label("Log new measurements", systemImage: "plus") }
                .font(.subheadline.bold())
        }
        .card()
    }

    @ViewBuilder
    private func stat(_ title: String, _ value: Double?, unit: String, prev: Double?, start: Double?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text("\(value.clean) \(unit)").font(.headline.monospacedDigit())
                if let prev, prev != value {
                    let d = value - prev
                    Text("\(d > 0 ? "+" : "")\(d.clean) vs last").font(.caption2).foregroundStyle(.secondary)
                }
                if let start, start != value, start != prev {
                    let d = value - start
                    Text("\(d > 0 ? "+" : "")\(d.clean) since start").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trendCard: some View {
        let points = measurements.compactMap { m in metric.value(m).map { (m.date, $0) } }
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Metric", selection: $metric) { ForEach(Metric.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
            if points.count < 2 {
                Text("Log this twice to see a trend.").font(.callout).foregroundStyle(.secondary)
            } else {
                Chart(points, id: \.0) { p in
                    LineMark(x: .value("Date", p.0), y: .value(metric.rawValue, p.1)).interpolationMethod(.catmullRom)
                    PointMark(x: .value("Date", p.0), y: .value(metric.rawValue, p.1))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .foregroundStyle(Theme.accent2)
                .frame(height: 170)
            }
        }
        .card()
    }

    private var photoCompareCard: some View {
        let withPhotos = measurements.filter { $0.frontPhoto != nil || $0.sidePhoto != nil }
        let latest = withPhotos.first
        let first = withPhotos.count > 1 ? withPhotos.last : nil
        return VStack(alignment: .leading, spacing: 10) {
            Text("Progress photos").font(.headline)
            HStack(spacing: 10) {
                if let first { photoColumn(first, label: "Start") }
                if let latest { photoColumn(latest, label: "Now") }
            }
        }
        .card()
    }

    private func photoColumn(_ m: BodyMeasurement, label: String) -> some View {
        VStack(spacing: 6) {
            if let data = m.frontPhoto ?? m.sidePhoto, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 220).clipShape(.rect(cornerRadius: 14))
            }
            Text("\(label) · \(m.date.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func assessmentCard(_ latest: BodyMeasurement) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Coach body assessment", systemImage: "figure.arms.open").font(.headline)
            if let text = latest.aiAssessment {
                Text(text).font(.callout)
                ShareLink(item: "*\(AppInfo.name) body check · \(latest.date.formatted(date: .abbreviated, time: .omitted))*\n\(latest.summary)\n\n\(text)") {
                    Label("Share with my coach", systemImage: "square.and.arrow.up")
                }
            }
            if !latest.suggestedLagging.isEmpty {
                let current = profile.lagging
                let suggested = latest.suggestedLagging
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bring up next block").font(.subheadline.bold())
                    Text(suggested.map(\.label).joined(separator: ", ")).font(.callout)
                    if Set(suggested) == current {
                        Label("Your planner is prioritising these", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.green)
                    } else {
                        Button {
                            var p = ProfileStore.load()
                            p.laggingMuscles = suggested.map(\.rawValue)
                            ProfileStore.save(p)
                            profile = p
                            Haptics.success()
                        } label: { Label("Prioritise these in my plans", systemImage: "target") }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(10)
                .background(Theme.accent2.opacity(0.1), in: .rect(cornerRadius: 12))
            }
            if latest.hasPhotos {
                Text("Monthly photo review: the coach compares today's photos with your first ones and updates the notes your planner reads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if assessing { LoadingCoach(text: "Coach is comparing your measurements and photos…") }
            Button { Task { await assess(latest) } } label: {
                Label(latest.aiAssessment == nil ? "Assess my progress" : "Re-assess", systemImage: "sparkles")
            }
            .disabled(assessing || !settings.isConfigured)
            if !settings.isConfigured {
                Text("Add your AI key in Settings to get assessments.").font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        .card()
    }

    private var readinessCard: some View {
        let recent = Array(checkIns.prefix(14).reversed())
        return VStack(alignment: .leading, spacing: 10) {
            Text("Recovery, last 14 check-ins").font(.headline)
            if recent.count < 2 {
                Text("Check in daily and your sleep, soreness and energy trends show here.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(recent) { c in
                        LineMark(x: .value("Date", c.date), y: .value("Score", Double(c.energy)), series: .value("Metric", "Energy"))
                            .foregroundStyle(by: .value("Metric", "Energy"))
                        LineMark(x: .value("Date", c.date), y: .value("Score", Double(c.soreness)), series: .value("Metric", "Soreness"))
                            .foregroundStyle(by: .value("Metric", "Soreness"))
                        LineMark(x: .value("Date", c.date), y: .value("Score", c.sleepHours / 2), series: .value("Metric", "Sleep ÷ 2"))
                            .foregroundStyle(by: .value("Metric", "Sleep ÷ 2"))
                    }
                }
                .chartForegroundStyleScale(["Energy": Theme.good, "Soreness": Theme.protein, "Sleep ÷ 2": Theme.accent2])
                .chartYScale(domain: 0...6)
                .frame(height: 160)
            }
        }
        .card()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Measurement log").font(.headline)
            ForEach(measurements.prefix(20)) { m in
                HStack(alignment: .top) {
                    Text(m.summary).font(.caption)
                    Spacer()
                    if m.hasPhotos { Image(systemName: "photo").foregroundStyle(.secondary) }
                }
                .contextMenu { Button("Delete", role: .destructive) { context.delete(m) } }
            }
            if measurements.isEmpty { Text("Nothing logged yet.").font(.caption).foregroundStyle(.secondary) }
        }
        .card()
    }

    private func assess(_ latest: BodyMeasurement) async {
        assessing = true
        defer { assessing = false }
        do {
            let result = try await CoachService(settings: settings).bodyAssessment(
                measurements: Array(measurements.prefix(8)), checkIns: Array(checkIns.prefix(7)))
            latest.aiAssessment = result.assessment
            latest.suggestedLagging = (result.laggingMuscles ?? []).compactMap(Muscle.init(rawValue:))
            if let notes = result.coachNotes, !notes.isEmpty {
                var p = ProfileStore.load()
                p.coachNotes = notes
                ProfileStore.save(p)
                profile = p
            }
            error = nil
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AddMeasurementView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var profile = ProfileStore.load()
    @State private var weight: Double?
    @State private var bodyFat: Double?
    @State private var waist: Double?
    @State private var chest: Double?
    @State private var arm: Double?
    @State private var thigh: Double?
    @State private var hips: Double?
    @State private var neck: Double?
    @State private var restingHR: Int?
    @State private var notes = ""
    @State private var front: Data?
    @State private var side: Data?
    @State private var back: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("Body weight (\(profile.unit.rawValue))", $weight)
                    row("Body fat (%)", $bodyFat)
                    HStack {
                        Text("Resting heart rate")
                        TextField("bpm", value: $restingHR, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Scale")
                } footer: {
                    Text("Weigh in the morning, after the bathroom, before food, for comparable numbers.")
                }
                Section {
                    row("Waist (cm)", $waist)
                    row("Chest (cm)", $chest)
                    row("Arm, flexed (cm)", $arm)
                    row("Thigh (cm)", $thigh)
                    row("Hips (cm)", $hips)
                    row("Neck (cm)", $neck)
                } header: {
                    Text("Tape")
                } footer: {
                    Text("Measure at the same spots each time: waist at the navel, arm at the peak, thigh at mid-point.")
                }
                Section {
                    HStack(spacing: 10) {
                        PhotoSlot(title: "Front", data: $front)
                        PhotoSlot(title: "Side", data: $side)
                        PhotoSlot(title: "Back", data: $back)
                    }
                } header: {
                    Text("Progress photos")
                } footer: {
                    Text("Same light, same spot, relaxed pose. Photos stay on your phone unless you ask for an assessment.")
                }
                Section("Notes") {
                    TextField("How do you feel about your progress?", text: $notes, axis: .vertical)
                }
            }
            .navigationTitle("Body check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).bold() }
            }
            .onAppear {
                weight = profile.bodyweight
                bodyFat = profile.bodyFatPercent
            }
        }
    }

    private func row(_ label: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(label)
            TextField("—", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }

    private func save() {
        let m = BodyMeasurement(notes: notes)
        m.bodyweight = weight; m.bodyFatPercent = bodyFat; m.waistCm = waist; m.chestCm = chest
        m.armCm = arm; m.thighCm = thigh; m.hipsCm = hips; m.neckCm = neck; m.restingHR = restingHR
        m.frontPhoto = front; m.sidePhoto = side; m.backPhoto = back
        context.insert(m)
        if let weight { profile.bodyweight = weight }
        if let bodyFat { profile.bodyFatPercent = bodyFat }
        ProfileStore.save(profile)
        Haptics.success()
        dismiss()
    }
}

struct PhotoSlot: View {
    let title: String
    @Binding var data: Data?
    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.12))
                if let data, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "camera")
                        Text(title).font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .frame(height: 120)
            .frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onChange(of: item) { _, newItem in
            Task { if let raw = try? await newItem?.loadTransferable(type: Data.self) { data = ImageTools.jpeg(raw) } }
        }
    }
}

/// The Me tab: training progress, body condition and the full profile in one place.
struct MeView: View {
    enum Page: String, CaseIterable, Identifiable {
        case progress = "Progress", muscles = "Muscles", bodyCheck = "Body", friends = "Friends", profile = "Profile"
        var id: String { rawValue }
    }
    @State private var page: Page = .progress

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $page) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                switch page {
                case .progress: ProgressContent()
                case .muscles: AnatomyView()
                case .bodyCheck: BodyView()
                case .friends: FriendsView()
                case .profile: ProfileEditor()
                }
            }
            .navigationTitle("Me")
        }
    }
}
