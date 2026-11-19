import Foundation
import SwiftData

/// A gym session as it happened (SPEC §3). `endedAt == nil` while it is in progress. The app never
/// rewrites a finished workout; the owner may edit it to fix typos.
@Model
final class Workout {
    var workoutId: String = UUID().uuidString
    var startedAt: Date = Date.now
    var endedAt: Date?
    /// The plan day it was started from (`PlanDay.dayId`), if any.
    var planDayId: String?
    var title: String = ""
    var notes: String = ""
    var generalWarmupDone: Bool = false
    /// The `HKWorkout` this session was saved as in Health (SPEC phase 2 #6), so it is written once.
    var healthWorkoutId: String?
    /// Set when the workout was logged on the watch: its id there, so it is stored once (SPEC phase 2W #5).
    var watchWorkoutId: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutEntry.workout)
    var entries: [WorkoutEntry]? = []

    init(startedAt: Date = .now, planDayId: String? = nil, title: String = "") {
        self.startedAt = startedAt
        self.planDayId = planDayId
        self.title = title
    }

    var sortedEntries: [WorkoutEntry] {
        (entries ?? []).sorted { $0.order < $1.order }
    }

    var isFinished: Bool { endedAt != nil }
}

/// One exercise in a workout, stamped with the plan it was built from.
@Model
final class WorkoutEntry {
    var exerciseId: String = ""
    var order: Int = 0
    var plannedSets: Int = 0
    var plannedRepsMin: Int = 0
    var plannedReps: Int = 0
    var plannedRestSeconds: Int = 90
    var excludeFromProgression: Bool = false
    var supersetGroup: Int?
    var workout: Workout?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.entry)
    var sets: [WorkoutSet]? = []

    init(exerciseId: String, order: Int, plannedSets: Int, plannedRepsMin: Int, plannedReps: Int,
         plannedRestSeconds: Int) {
        self.exerciseId = exerciseId
        self.order = order
        self.plannedSets = plannedSets
        self.plannedRepsMin = plannedRepsMin
        self.plannedReps = plannedReps
        self.plannedRestSeconds = plannedRestSeconds
    }

    var sortedSets: [WorkoutSet] {
        (sets ?? []).sorted { $0.order < $1.order }
    }
}

/// One set. Weight in kg.
@Model
final class WorkoutSet {
    var order: Int = 0
    var kindRaw: String = SetKind.working.rawValue
    var weight: Double?
    var reps: Int?
    var done: Bool = false
    /// Reps in reserve, 0–5, when the owner logs it.
    var rir: Int?
    var completedAt: Date?
    var entry: WorkoutEntry?

    init(order: Int, kind: SetKind, weight: Double? = nil, reps: Int? = nil, done: Bool = false) {
        self.order = order
        self.kindRaw = kind.rawValue
        self.weight = weight
        self.reps = reps
        self.done = done
    }

    var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }
}
