import Foundation
import HealthKit
import Observation

/// The Health workout session on the watch (SPEC phase 2W #4): traditional strength training, indoors.
/// While it runs the app stays active with the wrist down, heart rate and active energy come in live, and
/// at the end the workout is saved to Health with them. Without Health permission logging still works.
@MainActor
@Observable
final class WorkoutSessionManager {
    private(set) var heartRate: Double?
    private(set) var activeEnergy: Double = 0
    private(set) var isRunning = false

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var relay: SessionRelay?

    nonisolated static let heartRateType = HKQuantityType(.heartRate)
    nonisolated static let energyType = HKQuantityType(.activeEnergyBurned)

    /// `-noHealth` (debug builds) skips the session, so UI tests run without the permission sheet.
    var isAvailable: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noHealth") { return false }
        #endif
        return HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization() async {
        guard isAvailable else { return }
        try? await store.requestAuthorization(toShare: [HKObjectType.workoutType(), Self.energyType],
                                              read: [Self.heartRateType, Self.energyType])
    }

    /// Starts the session; does nothing when Health is unavailable or refused.
    func start(at date: Date = .now) async {
        guard isAvailable, session == nil else { return }
        await requestAuthorization()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        guard let session = try? HKWorkoutSession(healthStore: store, configuration: configuration) else { return }
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        let relay = SessionRelay { [weak self] heartRate, energy in
            if let heartRate { self?.heartRate = heartRate }
            if let energy { self?.activeEnergy = energy }
        }
        builder.delegate = relay
        self.session = session
        self.builder = builder
        self.relay = relay
        session.startActivity(with: date)
        do {
            try await builder.beginCollection(at: date)
            isRunning = true
        } catch {
            session.end()
            self.session = nil
            self.builder = nil
        }
    }

    /// Ends the session and saves the workout to Health. Returns its id, or nil when nothing was saved.
    func end(at date: Date = .now) async -> String? {
        guard let session, let builder else { return nil }
        session.end()
        defer {
            self.session = nil
            self.builder = nil
            self.relay = nil
            isRunning = false
            heartRate = nil
            activeEnergy = 0
        }
        do {
            try await builder.endCollection(at: date)
            let workout = try await builder.finishWorkout()
            return workout?.uuid.uuidString
        } catch {
            return nil
        }
    }

    /// Ends without saving (a discarded workout).
    func discard() {
        session?.end()
        builder?.discardWorkout()
        session = nil
        builder = nil
        relay = nil
        isRunning = false
    }
}

/// Hands live heart rate (bpm) and total active energy (kcal) from the builder to the main actor.
private final class SessionRelay: NSObject, HKLiveWorkoutBuilderDelegate, Sendable {
    private let update: @MainActor @Sendable (Double?, Double?) -> Void

    init(update: @escaping @MainActor @Sendable (Double?, Double?) -> Void) {
        self.update = update
    }

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heartRate = collectedTypes.contains(WorkoutSessionManager.heartRateType)
            ? workoutBuilder.statistics(for: WorkoutSessionManager.heartRateType)?.mostRecentQuantity()?.doubleValue(for: bpm)
            : nil
        let energy = collectedTypes.contains(WorkoutSessionManager.energyType)
            ? workoutBuilder.statistics(for: WorkoutSessionManager.energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
            : nil
        let update = self.update
        Task { @MainActor in update(heartRate, energy) }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
