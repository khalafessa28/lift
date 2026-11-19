import Foundation

/// Brings Health body-mass samples into the local log without duplicates.
@MainActor
enum HealthSync {
    /// Returns how many weigh-ins were added.
    @discardableResult
    static func importWeights(_ samples: [HealthWeight], into repo: NutritionRepository) -> Int {
        let known = Set(repo.weights().compactMap(\.healthSampleId))
        var added = 0
        for s in samples where !s.writtenByThisApp && !known.contains(s.id) {
            repo.logWeight(kg: s.kg, date: s.date, source: .health, healthSampleId: s.id)
            added += 1
        }
        return added
    }

    /// Start and end of a workout that should be written to Health: finished, not written yet,
    /// and at least a minute long (SPEC phase 2 #6).
    static func workoutToSave(_ workout: Workout) -> (start: Date, end: Date)? {
        guard let end = workout.endedAt, workout.healthWorkoutId == nil,
              end.timeIntervalSince(workout.startedAt) >= minWorkoutSeconds else { return nil }
        return (workout.startedAt, end)
    }

    static let minWorkoutSeconds: TimeInterval = 60

    /// Whether a Health sample comes from this app or its watch app (`<own>.watchkitapp`), which saves the
    /// workouts logged on the watch (SPEC phase 2W #4).
    static func isOwnSource(_ bundleId: String?, own: String?) -> Bool {
        guard let bundleId, let own else { return false }
        return bundleId == own || bundleId.hasPrefix(own + ".")
    }
}
