import Foundation
import HealthKit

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

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [Self.bodyMassType],
                                             read: [Self.stepType, Self.bodyMassType])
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
}
