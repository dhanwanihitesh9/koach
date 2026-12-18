import SwiftUI
import SwiftData

@Model
final class WaterEntry {
    var date: Date
    var milliliters: Double
    var healthID: String?

    init(date: Date = .now, milliliters: Double) {
        self.date = date
        self.milliliters = milliliters
    }
}

/// Water for one day against the profile target, with quick-add buttons.
struct WaterRow: View {
    let day: Date
    @Environment(\.modelContext) private var context
    @Query(sort: \WaterEntry.date, order: .reverse) private var water: [WaterEntry]
    @State private var profile = ProfileStore.load()

    private var dayWater: [WaterEntry] { water.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var total: Double { dayWater.reduce(0) { $0 + $1.milliliters } }
    private var target: Double { max(profile.waterTargetLiters, 0.5) * 1000 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Water", systemImage: "drop.fill").font(.subheadline.bold()).foregroundStyle(Theme.fat)
                Spacer()
                Text("\((total / 1000).clean) / \((target / 1000).clean) L").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: min(total, target), total: target).tint(Theme.fat)
            HStack {
                ForEach([250.0, 500.0, 750.0], id: \.self) { ml in
                    Button("+\(Int(ml)) ml") { add(ml) }.buttonStyle(.bordered).font(.caption.bold())
                }
                Spacer()
                if let last = dayWater.first {
                    Button { undo(last) } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.borderless)
                }
            }
        }
        .onAppear { profile = ProfileStore.load() }
    }

    private func entryDate() -> Date {
        Calendar.current.isDateInToday(day) ? .now : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private func add(_ ml: Double) {
        let entry = WaterEntry(date: entryDate(), milliliters: ml)
        context.insert(entry)
        Haptics.tap()
        Task { entry.healthID = await HealthService.shared.saveWater(milliliters: ml, date: entry.date) }
    }

    private func undo(_ entry: WaterEntry) {
        if let id = entry.healthID { HealthService.shared.deleteSample(id: id, kind: .water) }
        context.delete(entry)
    }
}

/// Keeps logged foods mirrored in Apple Health.
@MainActor
enum FoodHealthSync {
    static func save(_ f: FoodEntry) {
        Task {
            f.healthID = await HealthService.shared.saveFood(name: f.name, date: f.date, calories: f.calories, protein: f.protein,
                                                             carbs: f.carbs, fat: f.fat, fiber: f.fiber)
        }
    }

    static func remove(_ f: FoodEntry) {
        if let id = f.healthID { HealthService.shared.deleteSample(id: id, kind: .food) }
        f.healthID = nil
    }

    /// After an edit: replace the Health copy with the new numbers.
    static func update(_ f: FoodEntry) {
        guard f.healthID != nil else { return }
        remove(f)
        save(f)
    }
}
