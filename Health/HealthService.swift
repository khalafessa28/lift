import Foundation
import HealthKit

/// A workout recorded by any app in Health (Apple Watch, GymNation, …).
struct HealthWorkout: Equatable, Sendable, Identifiable {
    var id: String
    var activity: UInt
    var start: Date
    var duration: TimeInterval
    var kcal: Double?
    var source: String
    /// True when this app wrote it (a finished workout already in the local log).
    var writtenByThisApp = false
}

/// A body-mass sample read from Health.
struct HealthWeight: Equatable, Sendable {
    var id: String
    var date: Date
    var kg: Double
    /// True when this app wrote the sample (it is already in the local log).
    var writtenByThisApp: Bool
}

/// Thin wrapper over HealthKit: steps (read) and body mass (read/write). Opt-in only (SPEC §8, §12).
@MainActor
final class HealthService {
    private let store = HKHealthStore()

    static let stepType = HKQuantityType(.stepCount)
    static let bodyMassType = HKQuantityType(.bodyMass)
    static let workoutType = HKObjectType.workoutType()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static let activeEnergyType = HKQuantityType(.activeEnergyBurned)
    static let sleepType = HKCategoryType(.sleepAnalysis)
    static let dietaryTypes: [HKQuantityType] = [
        HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryFatTotal),
    ]
    /// Bump when the read or write set grows so existing users are asked again (SPEC §16).
    /// 3: workouts are written (phase 2 #6).
    static let permissionsVersion = 3

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        var read: Set<HKObjectType> = [Self.stepType, Self.bodyMassType, Self.activeEnergyType,
                                       Self.workoutType, Self.sleepType]
        Self.dietaryTypes.forEach { read.insert($0) }
        try await store.requestAuthorization(toShare: [Self.bodyMassType, Self.workoutType], read: read)
    }

    private var ownBundle: String? { Bundle.main.bundleIdentifier }

    /// Active energy per day (kcal) for the `days` days ending on `endDay`, keyed by start of day.
    func dailyActiveEnergy(days: Int, endingOn endDay: Date, calendar: Calendar = .current) async throws -> [Date: Double] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDay)) ?? endDay
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: Self.activeEnergyType,
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        let collection = try await query.result(for: store)
        var energy: [Date: Double] = [:]
        for stats in collection.statistics() {
            energy[calendar.startOfDay(for: stats.startDate)] = stats.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        }
        return energy
    }

    /// Workouts that started on the given day, from any app.
    func workouts(on day: Date, calendar: Calendar = .current) async throws -> [HealthWorkout] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store).map { w in
            HealthWorkout(id: w.uuid.uuidString, activity: w.workoutActivityType.rawValue, start: w.startDate,
                          duration: w.duration,
                          kcal: w.statistics(for: Self.activeEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                          source: w.sourceRevision.source.name,
                          writtenByThisApp: HealthSync.isOwnSource(w.sourceRevision.source.bundleIdentifier, own: ownBundle))
        }
    }

    /// Time asleep in the 24 hours before `now`. Sources are not added together (watch and phone
    /// both record sleep); the source with the most sleep wins.
    func sleepLastNight(now: Date = .now) async throws -> TimeInterval? {
        let start = now.addingTimeInterval(-24 * 3600)
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: Self.sleepType, predicate: HKQuery.predicateForSamples(withStart: start, end: now))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        var bySource: [String: TimeInterval] = [:]
        for sample in try await query.result(for: store) where asleep.contains(sample.value) {
            bySource[sample.sourceRevision.source.bundleIdentifier, default: 0] += sample.endDate.timeIntervalSince(sample.startDate)
        }
        return bySource.values.max()
    }

    /// Calories and macros other apps saved to Health for the day (this app's own samples excluded).
    func dietaryFromOtherApps(on day: Date, calendar: Calendar = .current) async throws -> Macros? {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        var totals = [Double](repeating: 0, count: Self.dietaryTypes.count)
        var found = false
        for (index, type) in Self.dietaryTypes.enumerated() {
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
                sortDescriptors: [])
            let unit: HKUnit = index == 0 ? .kilocalorie() : .gram()
            for sample in try await query.result(for: store) where sample.sourceRevision.source.bundleIdentifier != ownBundle {
                totals[index] += sample.quantity.doubleValue(for: unit)
                found = true
            }
        }
        guard found else { return nil }
        return Macros(kcal: totals[0], protein: totals[1], carbs: totals[2], fat: totals[3])
    }

    /// Total steps on the given day (0 when nothing recorded or access was not granted).
    func steps(on day: Date, calendar: Calendar = .current) async throws -> Int {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: Self.stepType, predicate: predicate), options: .cumulativeSum)
        let result = try await query.result(for: store)
        return Int(result?.sumQuantity()?.doubleValue(for: .count()) ?? 0)
    }

    /// Steps per day for the `days` days ending on `endDay`, keyed by start of day.
    func dailySteps(days: Int, endingOn endDay: Date, calendar: Calendar = .current) async throws -> [Date: Int] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDay)) ?? endDay
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: Self.stepType,
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        let collection = try await query.result(for: store)
        var steps: [Date: Int] = [:]
        for stats in collection.statistics() {
            steps[calendar.startOfDay(for: stats.startDate)] = Int(stats.sumQuantity()?.doubleValue(for: .count()) ?? 0)
        }
        return steps
    }

    func bodyMass(since: Date) async throws -> [HealthWeight] {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.bodyMassType,
                                         predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = try await query.result(for: store)
        let ownBundle = Bundle.main.bundleIdentifier
        return samples.map {
            HealthWeight(id: $0.uuid.uuidString, date: $0.startDate,
                         kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                         writtenByThisApp: $0.sourceRevision.source.bundleIdentifier == ownBundle)
        }
    }

    /// Saves a weigh-in to Health and returns the new sample's id.
    @discardableResult
    func saveBodyMass(kg: Double, date: Date) async throws -> String {
        let sample = HKQuantitySample(type: Self.bodyMassType,
                                      quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
                                      start: date, end: date)
        try await store.save(sample)
        return sample.uuid.uuidString
    }

    /// Saves a finished gym session as a traditional strength training workout and returns its id
    /// (SPEC phase 2 #6). Start and end only: no energy is estimated, Health computes nothing from it.
    func saveStrengthWorkout(start: Date, end: Date) async throws -> String? {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: start)
        try await builder.endCollection(at: end)
        return try await builder.finishWorkout()?.uuid.uuidString
    }
}
