import Foundation

/// The set that follows a ticked one, for the rest Live Activity (SPEC §4, phase 3 #2). Same order as the
/// watch (`WorkoutCursor`): a drop set right away, supersets round by round, otherwise the next set not done.
struct NextSet: Equatable, Sendable {
    var exerciseId: String
    var kind: SetKind
    /// Position among the exercise's working, drop and extra sets (1-based); nil for a warm-up.
    var number: Int?
    /// How many such sets the exercise has.
    var count: Int
    var weightKg: Double?
    var reps: Int?

    static func after(entry: Int, set: Int, in workout: LoggedWorkout) -> NextSet? {
        guard let position = WorkoutCursor.next(after: SetPosition(entry: entry, set: set), in: workout) else { return nil }
        let next = workout.entries[position.entry]
        let target = next.sets[position.set]
        let counted = next.sets.indices.filter { next.sets[$0].kind != .warmup }
        let number = target.kind == .warmup ? nil : counted.firstIndex(of: position.set).map { $0 + 1 }
        return NextSet(exerciseId: next.exerciseId, kind: target.kind, number: number, count: counted.count,
                       weightKg: target.weight, reps: target.reps)
    }
}
