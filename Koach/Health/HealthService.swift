import Foundation
import HealthKit
import Observation

/// What Apple Health knows about today, gathered on the phone. Nothing here leaves the device
/// except the short summary line the planner adds to its prompt.
struct HealthSnapshot: Equatable {
    var date: Date
    var sleepHours: Double?
    var hrv: Double?              // ms, most recent in the last 36 hours
    var hrvBaseline: Double?      // ms, 30-day average
    var restingHR: Double?        // bpm, most recent in the last 36 hours
    var restingHRBaseline: Double?
    var stepsToday: Double?
    var activeEnergyToday: Double?
    var otherWorkouts: [String] = []   // last 3 days, from other apps and devices

    /// True when a band or watch has given Koach something beyond phone steps.
    var hasWearableData: Bool { hrv != nil || restingHR != nil || sleepHours != nil }

    var promptLine: String {
        var parts: [String] = []
        if let v = sleepHours { parts.append("sleep \(v.clean) h") }
        if let v = hrv { parts.append("HRV \(Int(v)) ms" + (hrvBaseline.map { " (30-day avg \(Int($0)))" } ?? "")) }
        if let v = restingHR { parts.append("resting HR \(Int(v))" + (restingHRBaseline.map { " (avg \(Int($0)))" } ?? "")) }
        if let v = stepsToday { parts.append("\(Int(v)) steps today") }
        if let v = activeEnergyToday { parts.append("\(Int(v)) active kcal today") }
        return parts.isEmpty ? "no data" : parts.joined(separator: ", ")
    }
}

/// Heart rate and energy measured during one Koach session, when a watch or band recorded them.
struct SessionHealthStats {
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    var activeCalories: Double?
}

@Observable
@MainActor
final class HealthService {
    static let shared = HealthService()

    private let store = HKHealthStore()
    private(set) var snapshot: HealthSnapshot?
    private(set) var refreshing = false
    var lastError: String?

    /// The user turned on Apple Health in Koach (iOS never says whether read access was granted).
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "health.enabled") }
    }

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "health.enabled")
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(),
         HKQuantityType(.heartRate),
         HKQuantityType(.activeEnergyBurned),
         HKQuantityType(.heartRateVariabilitySDNN),
         HKQuantityType(.restingHeartRate),
         HKQuantityType(.stepCount),
         HKCategoryType(.sleepAnalysis)]
    }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned),
         HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein),
         HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryFatTotal),
         HKQuantityType(.dietaryFiber), HKQuantityType(.dietaryWater)]
    }

    /// Meals and water go to Apple Health too, unless the user turns it off.
    var syncNutrition: Bool {
        get { UserDefaults.standard.object(forKey: "health.syncNutrition") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "health.syncNutrition") }
    }

    /// Shows Apple's permission sheet. Returns false only when Health is unavailable or the request failed.
    @discardableResult
    func requestAccess() async -> Bool {
        guard isAvailable else {
            lastError = "Apple Health isn't available on this device."
            return false
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            enabled = true
            lastError = nil
            await refresh()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func refresh(now: Date = .now) async {
        guard enabled, isAvailable, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        var snap = HealthSnapshot(date: now)
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let ms = HKUnit.secondUnit(with: .milli)

        snap.sleepHours = await lastNightSleep(now: now)

        let recent = now.addingTimeInterval(-36 * 3600)
        let month = now.addingTimeInterval(-30 * 86_400)
        let hrv = await samples(.heartRateVariabilitySDNN, from: month, to: now, unit: ms)
        snap.hrv = hrv.last(where: { $0.date >= recent })?.value
        snap.hrvBaseline = hrv.count >= 5 ? hrv.map(\.value).reduce(0, +) / Double(hrv.count) : nil
        let rhr = await samples(.restingHeartRate, from: month, to: now, unit: bpm)
        snap.restingHR = rhr.last(where: { $0.date >= recent })?.value
        snap.restingHRBaseline = rhr.count >= 5 ? rhr.map(\.value).reduce(0, +) / Double(rhr.count) : nil

        snap.stepsToday = await sum(.stepCount, from: today, to: now, unit: .count())
        snap.activeEnergyToday = await sum(.activeEnergyBurned, from: today, to: now, unit: .kilocalorie())
        snap.otherWorkouts = await otherWorkouts(since: now.addingTimeInterval(-3 * 86_400))
        snapshot = snap
    }

    // MARK: Reading

    private struct Point { var date: Date; var value: Double }

    private func samples(_ id: HKQuantityTypeIdentifier, from: Date, to: Date, unit: HKUnit) async -> [Point] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .forward)])
        let results = (try? await descriptor.result(for: store)) ?? []
        return results.map { Point(date: $0.endDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    private func sum(_ id: HKQuantityTypeIdentifier, from: Date, to: Date, unit: HKUnit) async -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate), options: .cumulativeSum)
        guard let stats = try? await descriptor.result(for: store),
              let value = stats.sumQuantity()?.doubleValue(for: unit), value > 0 else { return nil }
        return value
    }

    /// Hours asleep between 6 pm yesterday and noon today. When several devices log sleep,
    /// the source with the most sleep wins so overlapping records are not double counted.
    private func lastNightSleep(now: Date) async -> Double? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard let start = cal.date(byAdding: .hour, value: -6, to: today),
              let end = cal.date(byAdding: .hour, value: 12, to: today) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: min(end, now))
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        guard let results = try? await descriptor.result(for: store), !results.isEmpty else { return nil }
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        var bySource: [String: Double] = [:]
        for s in results where asleep.contains(s.value) {
            bySource[s.sourceRevision.source.bundleIdentifier, default: 0] += s.endDate.timeIntervalSince(s.startDate)
        }
        guard let best = bySource.values.max(), best > 0 else { return nil }
        return (best / 3600 * 10).rounded() / 10
    }

    private func otherWorkouts(since: Date) async -> [String] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: .now)
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        let results = (try? await descriptor.result(for: store)) ?? []
        let mine = Bundle.main.bundleIdentifier
        return results.filter { $0.sourceRevision.source.bundleIdentifier != mine }.prefix(6).map { w in
            var text = "\(Self.name(w.workoutActivityType)) \(Int(w.duration / 60)) min"
            if let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
                text += ", \(Int(kcal)) kcal"
            }
            return text + " (\(w.startDate.formatted(.dateTime.weekday(.abbreviated).hour().minute())))"
        }
    }

    /// Average and max heart rate and active energy recorded during a session.
    func sessionStats(start: Date, end: Date) async -> SessionHealthStats {
        guard enabled, isAvailable, end > start else { return SessionHealthStats() }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hr = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: predicate),
                                             options: [.discreteAverage, .discreteMax])
        let hrStats = try? await hr.result(for: store)
        var stats = SessionHealthStats()
        stats.avgHeartRate = hrStats?.averageQuantity()?.doubleValue(for: bpm)
        stats.maxHeartRate = hrStats?.maximumQuantity()?.doubleValue(for: bpm)
        stats.activeCalories = await sum(.activeEnergyBurned, from: start, to: end, unit: .kilocalorie())
        return stats
    }

    // MARK: Writing

    /// Saves a finished Koach session to Apple Health as a strength workout.
    func saveWorkout(title: String, start: Date, end: Date, calories: Double) async throws {
        guard enabled, isAvailable, end > start else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        if calories > 0 {
            let sample = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                                          quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                                          start: start, end: end)
            try await builder.addSamples([sample])
        }
        try await builder.addMetadata([HKMetadataKeyWorkoutBrandName: AppInfo.name, "KoachSession": title])
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    // MARK: Nutrition

    enum SampleKind { case food, water }

    private static let koachKey = "KoachEntryID"

    /// Saves a logged food as an Apple Health food entry. Returns the id Koach tagged it with, or nil when not saved.
    func saveFood(name: String, date: Date, calories: Double, protein: Double, carbs: Double, fat: Double, fiber: Double?) async -> String? {
        guard enabled, syncNutrition, isAvailable else { return nil }
        let tag = UUID().uuidString
        let meta: [String: Any] = [Self.koachKey: tag, HKMetadataKeyFoodType: name]
        func sample(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double) -> HKQuantitySample? {
            guard value > 0 else { return nil }
            return HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: value),
                                    start: date, end: date, metadata: meta)
        }
        let samples: [HKQuantitySample] = [
            sample(.dietaryEnergyConsumed, .kilocalorie(), calories),
            sample(.dietaryProtein, .gram(), protein),
            sample(.dietaryCarbohydrates, .gram(), carbs),
            sample(.dietaryFatTotal, .gram(), fat),
            sample(.dietaryFiber, .gram(), fiber ?? 0),
        ].compactMap { $0 }
        guard !samples.isEmpty else { return nil }
        let food = HKCorrelation(type: HKCorrelationType(.food), start: date, end: date, objects: Set(samples), metadata: meta)
        do {
            try await store.save(food)
            return tag
        } catch {
            return nil
        }
    }

    func saveWater(milliliters: Double, date: Date) async -> String? {
        guard enabled, syncNutrition, isAvailable, milliliters > 0 else { return nil }
        let tag = UUID().uuidString
        let s = HKQuantitySample(type: HKQuantityType(.dietaryWater),
                                 quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: milliliters),
                                 start: date, end: date, metadata: [Self.koachKey: tag])
        do {
            try await store.save(s)
            return tag
        } catch {
            return nil
        }
    }

    /// Removes what Koach saved for one food or water entry, when the user deletes or edits it in Koach.
    func deleteSample(id: String, kind: SampleKind) {
        guard enabled, isAvailable else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: Self.koachKey, allowedValues: [id])
        let types: [HKObjectType] = switch kind {
        case .water: [HKQuantityType(.dietaryWater)]
        case .food: [HKCorrelationType(.food), HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein),
                     HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryFatTotal), HKQuantityType(.dietaryFiber)]
        }
        for type in types {
            store.deleteObjects(of: type, predicate: predicate) { _, _, _ in }
        }
    }

    /// Rough energy for a lifting session when no watch measured it: about 5 METs.
    static func estimatedCalories(minutes: Double, bodyweightKg: Double) -> Double {
        (5.0 * 3.5 * bodyweightKg / 200 * minutes).rounded()
    }

    static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Ride"
        case .swimming: "Swim"
        case .hiking: "Hike"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength"
        case .highIntensityIntervalTraining: "HIIT"
        case .yoga: "Yoga"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .stairClimbing, .stairs: "Stairs"
        case .soccer: "Football"
        case .basketball: "Basketball"
        case .tennis, .badminton, .squash, .tableTennis: "Racket sport"
        case .crossTraining: "Cross training"
        case .coreTraining: "Core"
        case .pilates: "Pilates"
        case .dance, .socialDance, .cardioDance: "Dance"
        case .martialArts, .boxing, .kickboxing: "Combat sport"
        default: "Workout"
        }
    }
}
