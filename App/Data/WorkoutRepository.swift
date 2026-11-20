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

    /// This exercise's finished entries before `date`, newest first, as plain values.
    func history(for exerciseId: String, before date: Date = .distantFuture) -> [LoggedEntry] {
        finished().filter { $0.startedAt < date }.flatMap { workout in
            workout.sortedEntries.filter { $0.exerciseId == exerciseId }.map(record(of:))
        }
    }

    /// This exercise's finished entries with their dates, newest first (for charts).
    func sessions(for exerciseId: String) -> [(date: Date, entry: LoggedEntry)] {
        finished().flatMap { workout in
            workout.sortedEntries.filter { $0.exerciseId == exerciseId }.map { (workout.startedAt, record(of: $0)) }
        }
    }

    /// One strength series per exercise ever logged (for the strength trend, SPEC §13).
    func strengthSeries() -> [[StrengthPoint]] {
        let ids = Set(finished().flatMap { $0.sortedEntries.map(\.exerciseId) })
        return ids.sorted().map { Strength.series(sessions(for: $0)) }.filter { !$0.isEmpty }
    }

    /// Records each set of a workout entry sets, in set order (SPEC phase 2 #2).
    func records(in entry: WorkoutEntry) -> [[RecordKind]] {
        let before = entry.workout?.startedAt ?? .distantFuture
        return Strength.records(in: record(of: entry), history: history(for: entry.exerciseId, before: before))
    }

    /// The next target for an exercise (SPEC §5), from its history before `date`.
    func prescription(for exerciseId: String, plan: PlanTarget, catalog: TrainingCatalog,
                      before date: Date = .distantFuture) -> Prescription {
        SessionBuilder.prescription(for: exerciseId, plan: plan, catalog: catalog,
                                    history: history(for: exerciseId, before: date))
    }

    // MARK: Starting

    /// Starts a workout from a plan day with the sets `SessionBuilder` fills in (SPEC §5): the engine's
    /// targets, and warm-up sets before the first compound exercise of each muscle group.
    @discardableResult
    func start(from day: PlanDay, title: String, catalog: TrainingCatalog, now: Date = .now) -> Workout {
        let workout = Workout(startedAt: now, planDayId: day.dayId, title: title)
        context.insert(workout)
        let entries = SessionBuilder.entries(for: day.sortedItems.map(\.planned), catalog: catalog) {
            history(for: $0, before: now)
        }
        workout.entries = entries.enumerated().map { index, e in
            let entry = WorkoutEntry(exerciseId: e.exerciseId, order: index, plannedSets: e.plannedSets,
                                     plannedRepsMin: e.plannedRepsMin, plannedReps: e.plannedReps,
                                     plannedRestSeconds: e.plannedRestSeconds)
            entry.supersetGroup = e.supersetGroup
            entry.sets = e.sets.enumerated().map { WorkoutSet(order: $0, kind: $1.kind, weight: $1.weight, reps: $1.reps) }
            return entry
        }
        return workout
    }

    // MARK: Editing

    /// Adds a set at the end of an entry, copying the last set's weight and reps. A drop set is lighter
    /// (SetFlow.dropShare) and its reps are left to fill in.
    @discardableResult
    func addSet(to entry: WorkoutEntry, kind: SetKind = .working) -> WorkoutSet {
        let last = entry.sortedSets.last { $0.kind != .warmup }
        let weight = kind == .drop ? SetFlow.dropWeight(after: last?.weight) ?? last?.weight : last?.weight
        let set = WorkoutSet(order: (entry.sortedSets.last?.order ?? -1) + 1, kind: kind,
                             weight: weight, reps: kind == .drop ? nil : last?.reps ?? entry.plannedRepsMin)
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

    /// Swaps an exercise in the workout only (the plan stays). Sets not done yet take the new exercise's
    /// target; weights from the old exercise do not carry. Its progression starts from this session.
    func swap(_ entry: WorkoutEntry, to exerciseId: String, catalog: TrainingCatalog = .init(), now: Date = .now) {
        guard entry.exerciseId != exerciseId else { return }
        let started = entry.workout?.startedAt ?? now
        entry.exerciseId = exerciseId
        let next = prescription(for: exerciseId,
                                plan: PlanTarget(sets: entry.plannedSets, repsMin: entry.plannedRepsMin, reps: entry.plannedReps),
                                catalog: catalog, before: started)
        for set in entry.sortedSets where set.kind == .warmup && !set.done { remove(set) }
        for (i, set) in entry.sortedSets.filter({ $0.kind != .warmup }).enumerated() where !set.done {
            set.weight = next.weight
            set.reps = next.reps.isEmpty ? entry.plannedRepsMin : next.reps[min(i, next.reps.count - 1)]
        }
    }

    // MARK: Finishing

    /// Ends the workout and records the check-in it implies (kept if the owner already rated the session).
    func finish(_ workout: Workout, training: TrainingRepository, now: Date = .now) {
        workout.endedAt = now
        recordCheckIn(for: workout, training: training)
    }

    /// The check-in a finished workout implies (kept if the owner already rated the session).
    private func recordCheckIn(for workout: Workout, training: TrainingRepository) {
        let record = self.record(of: workout)
        let status = WorkoutLog.status(record)
        let existing = training.checkIns(on: workout.startedAt).first { $0.planDayId != nil && $0.planDayId == workout.planDayId }
        var checkIn = existing.map(training.record(of:)) ?? CheckInRecord(
            date: workout.startedAt, planDayId: workout.planDayId, kind: .gym, title: workout.title, status: status)
        checkIn.status = status
        training.checkIn(checkIn)
    }

    /// Stores a workout finished on the watch (SPEC phase 2W #5), once: a payload already stored is ignored
    /// and nil comes back. A workout started on the phone for the same plan day that day, with nothing
    /// ticked, was replaced by the watch and goes. The check-in follows like a workout finished here.
    @discardableResult
    func importFromWatch(_ payload: WatchWorkoutPayload, training: TrainingRepository) -> Workout? {
        let id = payload.id.uuidString
        guard !all().contains(where: { $0.watchWorkoutId == id }) else { return nil }
        let record = payload.workout
        for stale in all() where !stale.isFinished && stale.planDayId != nil && stale.planDayId == record.planDayId
            && calendar.isDate(stale.startedAt, inSameDayAs: record.startedAt)
            && !stale.sortedEntries.contains(where: { $0.sortedSets.contains(where: \.done) }) {
            context.delete(stale)
        }
        let workout = insert(record)
        workout.watchWorkoutId = id
        workout.healthWorkoutId = payload.healthWorkoutId
        for (entry, source) in zip(workout.sortedEntries, record.entries) {
            for (set, value) in zip(entry.sortedSets, source.sets) where value.done {
                set.completedAt = record.endedAt
            }
        }
        recordCheckIn(for: workout, training: training)
        return workout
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
                    sets: entry.sortedSets.map { LoggedSet(kind: $0.kind, weight: $0.weight, reps: $0.reps, done: $0.done, rir: $0.rir) },
                    supersetGroup: entry.supersetGroup)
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
            entry.supersetGroup = e.supersetGroup
            entry.sets = e.sets.enumerated().map { i, s in
                let set = WorkoutSet(order: i, kind: s.kind, weight: s.weight, reps: s.reps, done: s.done)
                set.rir = s.rir.map { min(max($0, 0), 5) }
                return set
            }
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
