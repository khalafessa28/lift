import Foundation

/// A workout being logged on the watch (SPEC phase 2W #2). Plain values so it survives the app being
/// closed and can be sent to the phone as it is.
struct ActiveWorkout: Codable, Equatable, Sendable {
    /// Stays the same from the watch to the phone, so the phone stores it once (phase 2W #5).
    var id = UUID()
    var workout: LoggedWorkout
    /// Exercise names in the phone's language, per entry.
    var names: [String]
    /// Best past sets per entry, for records (phase 2W #6).
    var history: [[LoggedSet]] = []
    var position: SetPosition?
    /// When the current rest ends; nil when not resting.
    var restEnd: Date?
    /// The Health workout the watch saved, once finished (phase 2W #4).
    var healthWorkoutId: String?

    init(session: WatchPlan.Session, now: Date) {
        workout = LoggedWorkout(startedAt: now, planDayId: session.planDayId, title: session.title,
                                entries: session.exercises.map(\.entry))
        names = session.exercises.map(\.name)
        history = session.exercises.map { $0.history ?? [] }
        position = WorkoutCursor.first(in: workout)
    }

    var isAllDone: Bool { WorkoutCursor.first(in: workout) == nil }

    func set(at p: SetPosition) -> LoggedSet? {
        guard workout.entries.indices.contains(p.entry), workout.entries[p.entry].sets.indices.contains(p.set) else { return nil }
        return workout.entries[p.entry].sets[p.set]
    }

    /// Ticks the set at `p`, moves to the next one and starts the rest it calls for. Returns the rest seconds.
    @discardableResult
    mutating func complete(_ p: SetPosition, now: Date) -> Int {
        guard set(at: p) != nil else { return 0 }
        workout.entries[p.entry].sets[p.set].done = true
        let next = WorkoutCursor.next(after: p, in: workout)
        let rest = WorkoutCursor.rest(after: p, next: next, in: workout)
        position = next
        restEnd = rest > 0 ? now.addingTimeInterval(TimeInterval(rest)) : nil
        return rest
    }

    /// The records the set at `p` sets when ticked, against past sessions and the sets already done in this
    /// one (SPEC §6, phase 2W #6). None the first time an exercise is done.
    func records(completing p: SetPosition) -> [RecordKind] {
        guard var set = set(at: p) else { return [] }
        set.done = true
        let past = history.indices.contains(p.entry) ? history[p.entry] : []
        let earlier = workout.entries[p.entry].sets.enumerated().filter { $0.offset != p.set && $0.element.done }.map(\.element)
        return Strength.records(of: set, against: past + earlier)
    }

    mutating func update(_ p: SetPosition, weight: Double?, reps: Int?) {
        guard set(at: p) != nil else { return }
        let old = workout.entries[p.entry].sets[p.set].weight
        workout.entries[p.entry].sets[p.set].weight = weight
        workout.entries[p.entry].sets[p.set].reps = reps
        // Like the phone: later working sets not done yet follow a changed weight when they still held the old one.
        guard workout.entries[p.entry].sets[p.set].kind == .working, weight != old else { return }
        for i in workout.entries[p.entry].sets.indices where i > p.set {
            let later = workout.entries[p.entry].sets[i]
            if later.kind == .working, !later.done, later.weight == nil || later.weight == old {
                workout.entries[p.entry].sets[i].weight = weight
            }
        }
    }

    /// Adds a set after the last one of an entry (a drop set is lighter) and makes it current.
    mutating func addSet(to entry: Int, kind: SetKind) {
        guard workout.entries.indices.contains(entry) else { return }
        let sets = workout.entries[entry].sets
        let last = sets.last { $0.kind != .warmup }
        let weight = kind == .drop ? SetFlow.dropWeight(after: last?.weight) ?? last?.weight : last?.weight
        let reps = kind == .drop ? last?.reps : last?.reps ?? workout.entries[entry].plannedRepsMin
        workout.entries[entry].sets.append(LoggedSet(kind: kind, weight: weight, reps: reps))
        position = SetPosition(entry: entry, set: workout.entries[entry].sets.count - 1)
        restEnd = nil
    }
}
