import Foundation
import SwiftData

/// Reads and writes logged workouts (SPEC §3, phase 2 #1).
@MainActor
struct WorkoutRepository {
    let context: ModelContext
    var calendar: Calendar = .current

    // MARK: Reading

    /// Every workout, newest first.
    func all() -> [Workout] {
        (try? context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))) ?? []
    }

    /// Finished workouts, newest first.
    func finished() -> [Workout] {
        all().filter(\.isFinished)
    }

    /// The workout in progress, if any (the newest when there are several).
    func active() -> Workout? {
        all().first { !$0.isFinished }
    }

    func workout(id: String) -> Workout? {
        all().first { $0.workoutId == id }
    }

    /// The latest finished entry for an exercise, before `date`.
    func lastEntry(for exerciseId: String, before date: Date = .distantFuture) -> WorkoutEntry? {
        for workout in finished() where workout.startedAt < date {
            if let entry = workout.sortedEntries.first(where: { $0.exerciseId == exerciseId }),
               entry.sortedSets.contains(where: { $0.done && $0.kind == .working }) {
                return entry
            }
        }
        return nil
    }

    // MARK: Starting

    /// Starts a workout from a plan day. Working sets are filled from the last time each exercise was done
    /// (weight and reps per set); otherwise reps start at the bottom of the range and the weight is left
    /// for the owner. Warm-up sets go before the first compound exercise of each muscle group when its
    /// weight is known.
    @discardableResult
    func start(from day: PlanDay, title: String, catalog: TrainingCatalog, now: Date = .now) -> Workout {
        let workout = Workout(startedAt: now, planDayId: day.dayId, title: title)
        context.insert(workout)
        let items = day.sortedItems
        let warm = Set(Warmup.entriesNeedingWarmup(items.map(\.exerciseId), catalog: catalog))
        workout.entries = items.enumerated().map { index, item in
            let entry = WorkoutEntry(exerciseId: item.exerciseId, order: index, plannedSets: item.sets,
                                     plannedRepsMin: item.repsMin, plannedReps: item.reps,
                                     plannedRestSeconds: item.restSeconds)
            let last = lastEntry(for: item.exerciseId, before: now)?.sortedSets.filter { $0.kind == .working } ?? []
            var sets: [LoggedSet] = (0..<max(item.sets, 0)).map { i in
                let previous = last.isEmpty ? nil : last[min(i, last.count - 1)]
                return LoggedSet(kind: .working, weight: previous?.weight, reps: previous?.reps ?? item.repsMin)
            }
            if warm.contains(index) {
                sets = Warmup.sets(beforeWorkingWeight: sets.first?.weight) + sets
            }
            entry.sets = sets.enumerated().map { WorkoutSet(order: $0, kind: $1.kind, weight: $1.weight, reps: $1.reps) }
            return entry
        }
        return workout
    }

    // MARK: Editing

    /// Adds a set at the end of an entry, copying the last set's weight and reps.
    @discardableResult
    func addSet(to entry: WorkoutEntry, kind: SetKind = .working) -> WorkoutSet {
        let last = entry.sortedSets.last { $0.kind != .warmup }
        let set = WorkoutSet(order: (entry.sortedSets.last?.order ?? -1) + 1, kind: kind,
                             weight: last?.weight, reps: last?.reps ?? entry.plannedRepsMin)
        insert(set, into: entry)
        return set
    }

    /// Puts suggested warm-up sets in front of an entry that has none, from its first working weight.
    /// Returns false when there is no weight to work from.
    @discardableResult
    func addWarmups(to entry: WorkoutEntry) -> Bool {
        guard !entry.sortedSets.contains(where: { $0.kind == .warmup }) else { return false }
        let weight = entry.sortedSets.first { $0.kind == .working }?.weight
        let warmups = Warmup.sets(beforeWorkingWeight: weight)
        guard !warmups.isEmpty else { return false }
        for set in entry.sortedSets { set.order += warmups.count }
        for (i, w) in warmups.enumerated() {
            insert(WorkoutSet(order: i, kind: .warmup, weight: w.weight, reps: w.reps), into: entry)
        }
        return true
    }

    /// Sets a weight. Later working sets that are not done follow it while they are empty or still hold
    /// this set's old weight, so the first weight typed fills the rest, keystroke by keystroke, and a
    /// weight changed on purpose further down is left alone.
    func setWeight(_ set: WorkoutSet, _ kg: Double?) {
        let old = set.weight
        set.weight = kg
        guard let kg, set.kind == .working, let entry = set.entry else { return }
        for later in entry.sortedSets where later.order > set.order && later.kind == .working && !later.done
            && (later.weight == nil || later.weight == old) {
            later.weight = kg
        }
    }

    func remove(_ set: WorkoutSet) {
        let entry = set.entry
        entry?.sets?.removeAll { $0 === set }
        context.delete(set)
        if let entry { for (i, s) in entry.sortedSets.enumerated() { s.order = i } }
    }

    /// Marks a set done or not; a done set keeps the time it was done.
    func setDone(_ set: WorkoutSet, _ done: Bool, now: Date = .now) {
        set.done = done
        set.completedAt = done ? now : nil
    }

    /// Swaps an exercise in the workout only (the plan stays). Weights from the old exercise do not carry.
    func swap(_ entry: WorkoutEntry, to exerciseId: String, now: Date = .now) {
        guard entry.exerciseId != exerciseId else { return }
        entry.exerciseId = exerciseId
        let last = lastEntry(for: exerciseId, before: now)?.sortedSets.filter { $0.kind == .working } ?? []
        for set in entry.sortedSets where set.kind == .warmup { remove(set) }
        for (i, set) in entry.sortedSets.enumerated() where !set.done {
            let previous = last.isEmpty ? nil : last[min(i, last.count - 1)]
            set.weight = previous?.weight
            set.reps = previous?.reps ?? entry.plannedRepsMin
        }
    }

    // MARK: Finishing

    /// Ends the workout and records the check-in it implies (kept if the owner already rated the session).
    func finish(_ workout: Workout, training: TrainingRepository, now: Date = .now) {
        workout.endedAt = now
        let record = self.record(of: workout)
        let status = WorkoutLog.status(record)
        let existing = training.checkIns(on: workout.startedAt).first { $0.planDayId != nil && $0.planDayId == workout.planDayId }
        var checkIn = existing.map(training.record(of:)) ?? CheckInRecord(
            date: workout.startedAt, planDayId: workout.planDayId, kind: .gym, title: workout.title, status: status)
        checkIn.status = status
        training.checkIn(checkIn)
    }

    func delete(_ workout: Workout) {
        context.delete(workout)
    }

    // MARK: Values

    func record(of workout: Workout) -> LoggedWorkout {
        LoggedWorkout(startedAt: workout.startedAt, endedAt: workout.endedAt, planDayId: workout.planDayId,
                      title: workout.title, notes: workout.notes, generalWarmupDone: workout.generalWarmupDone,
                      entries: workout.sortedEntries.map(record(of:)))
    }

    func record(of entry: WorkoutEntry) -> LoggedEntry {
        LoggedEntry(exerciseId: entry.exerciseId, plannedSets: entry.plannedSets, plannedRepsMin: entry.plannedRepsMin,
                    plannedReps: entry.plannedReps, plannedRestSeconds: entry.plannedRestSeconds,
                    excludeFromProgression: entry.excludeFromProgression,
                    sets: entry.sortedSets.map { LoggedSet(kind: $0.kind, weight: $0.weight, reps: $0.reps, done: $0.done) })
    }

    /// Inserts a workout from plain values (import).
    @discardableResult
    func insert(_ record: LoggedWorkout) -> Workout {
        let workout = Workout(startedAt: record.startedAt, planDayId: record.planDayId, title: record.title)
        workout.endedAt = record.endedAt
        workout.notes = record.notes
        workout.generalWarmupDone = record.generalWarmupDone
        context.insert(workout)
        workout.entries = record.entries.enumerated().map { index, e in
            let entry = WorkoutEntry(exerciseId: e.exerciseId, order: index, plannedSets: e.plannedSets,
                                     plannedRepsMin: e.plannedRepsMin, plannedReps: e.plannedReps,
                                     plannedRestSeconds: e.plannedRestSeconds)
            entry.excludeFromProgression = e.excludeFromProgression
            entry.sets = e.sets.enumerated().map { WorkoutSet(order: $0, kind: $1.kind, weight: $1.weight, reps: $1.reps, done: $1.done) }
            return entry
        }
        return workout
    }

    private func insert(_ set: WorkoutSet, into entry: WorkoutEntry) {
        context.insert(set)
        set.entry = entry
        if entry.sets == nil { entry.sets = [] }
        if !(entry.sets?.contains(set) ?? false) { entry.sets?.append(set) }
    }
}
