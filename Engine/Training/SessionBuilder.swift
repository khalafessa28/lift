import Foundation

/// One exercise of a plan day as plain values.
struct PlannedExercise: Equatable, Sendable {
    var exerciseId: String
    var sets: Int
    var repsMin: Int
    var reps: Int
    var restSeconds: Int
    var supersetGroup: Int?
}

/// The entries a workout starts with (SPEC §3, §5). The phone uses it to start a workout and to tell the
/// watch what today holds (phase 2W #1), so both always show the same targets.
enum SessionBuilder {
    /// Working sets get the progression engine's target: weight and reps per set, or the bottom of the range
    /// and an open weight the first time. Warm-up sets go before the first compound exercise of each muscle
    /// group when its weight is known. `history` gives an exercise's past entries, newest first.
    static func entries(for items: [PlannedExercise], catalog: TrainingCatalog,
                        history: (String) -> [LoggedEntry]) -> [LoggedEntry] {
        let warm = Set(Warmup.entriesNeedingWarmup(items.map(\.exerciseId), catalog: catalog))
        return items.enumerated().map { index, item in
            let next = prescription(for: item.exerciseId,
                                    plan: PlanTarget(sets: item.sets, repsMin: item.repsMin, reps: item.reps),
                                    catalog: catalog, history: history(item.exerciseId))
            var sets = next.reps.map { LoggedSet(kind: .working, weight: next.weight, reps: $0) }
            if warm.contains(index) {
                sets = Warmup.sets(beforeWorkingWeight: sets.first?.weight) + sets
            }
            return LoggedEntry(exerciseId: item.exerciseId, plannedSets: item.sets, plannedRepsMin: item.repsMin,
                               plannedReps: item.reps, plannedRestSeconds: item.restSeconds, sets: sets,
                               supersetGroup: item.supersetGroup)
        }
    }

    /// The next target for one exercise (SPEC §5), with its increment and bodyweight rule from the catalogue.
    static func prescription(for exerciseId: String, plan: PlanTarget, catalog: TrainingCatalog,
                             history: [LoggedEntry]) -> Prescription {
        let ex = catalog.exercises[exerciseId]
        let groups = Set((ex?.primary ?? []).map(\.group))
        return Progression.next(plan: plan, history: history, increment: Progression.increment(for: groups),
                                isBodyweight: ex?.isBodyweight ?? false)
    }
}
