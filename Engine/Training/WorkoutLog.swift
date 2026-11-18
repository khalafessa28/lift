import Foundation

/// What a logged set was for (SPEC §3). Only `working` sets count for progression (SPEC §5.1).
enum SetKind: String, Codable, Sendable, CaseIterable {
    case warmup, working, drop, extra
}

/// A set as plain values. Weight is in kg; nil until entered.
struct LoggedSet: Codable, Equatable, Sendable {
    var kind: SetKind = .working
    var weight: Double?
    var reps: Int?
    var done: Bool = false
    /// Reps in reserve, 0–5 (optional).
    var rir: Int?
}

/// One exercise in a workout, stamped with what the plan asked for at the time (SPEC §3).
struct LoggedEntry: Codable, Equatable, Sendable {
    var exerciseId: String
    var plannedSets: Int
    var plannedRepsMin: Int
    var plannedReps: Int
    var plannedRestSeconds: Int
    var excludeFromProgression: Bool = false
    var sets: [LoggedSet] = []

    var workingSets: [LoggedSet] { sets.filter { $0.kind == .working } }
}

/// A workout as plain values, for the rules, export and the coach.
struct LoggedWorkout: Codable, Equatable, Sendable {
    var startedAt: Date
    var endedAt: Date?
    var planDayId: String?
    var title: String = ""
    var notes: String = ""
    var generalWarmupDone: Bool = false
    var entries: [LoggedEntry] = []
}

/// How one exercise went against its plan (SPEC §5.1).
enum SessionReading: Equatable, Sendable {
    case hit, miss
}

enum WorkoutLog {
    /// SPEC §5.1: only the planned working sets count. Hit when every one of them was done with at least
    /// the bottom of the rep range; a set left undone, short reps or fewer sets than planned is a miss.
    static func reading(of entry: LoggedEntry) -> SessionReading {
        let planned = entry.workingSets.prefix(max(entry.plannedSets, 0))
        guard entry.plannedSets > 0, planned.count == entry.plannedSets else { return .miss }
        let allHit = planned.allSatisfy { $0.done && ($0.reps ?? 0) >= entry.plannedRepsMin }
        return allHit ? .hit : .miss
    }

    /// Done sets that are not warm-ups.
    static func doneHardSets(_ workout: LoggedWorkout) -> Int {
        workout.entries.reduce(0) { $0 + $1.sets.filter { $0.done && $0.kind != .warmup }.count }
    }

    /// Weight × reps over done non-warm-up sets, in kg.
    static func volume(_ workout: LoggedWorkout) -> Double {
        workout.entries.reduce(0) { total, entry in
            total + entry.sets.filter { $0.done && $0.kind != .warmup }.reduce(0) {
                $0 + ($1.weight ?? 0) * Double($1.reps ?? 0)
            }
        }
    }

    /// The check-in a finished workout implies: every planned working set done → done; some → partial;
    /// nothing → missed.
    static func status(_ workout: LoggedWorkout) -> CheckInStatus {
        let planned = workout.entries.reduce(0) { $0 + max($1.plannedSets, 0) }
        let done = workout.entries.reduce(0) { total, entry in
            total + entry.workingSets.prefix(max(entry.plannedSets, 0)).filter(\.done).count
        }
        if done == 0 { return doneHardSets(workout) > 0 ? .partial : .missed }
        return done >= planned ? .done : .partial
    }
}

// MARK: - Warm-up (owner's decision, 2026-11-18: a general warm-up plus warm-up sets)

/// A move of the general warm-up. The UI names and explains it.
enum WarmupMove: String, Codable, Sendable, CaseIterable {
    case lightCardio, armCircles, inclinePushUps, catCow, bodyweightSquats, hipCircles, legSwings
}

enum Warmup {
    /// Minutes of light cardio that open every gym session.
    static let cardioMinutes = 5
    /// Repetitions of each mobility move.
    static let moveReps = 10

    /// The general warm-up for a session that trains `groups`: light cardio, then one or two moves per
    /// area, in a fixed order, without repeats.
    static func moves(for groups: Set<MuscleGroup>) -> [WarmupMove] {
        var moves: [WarmupMove] = [.lightCardio]
        if !groups.isDisjoint(with: [.shoulders, .chest, .arms]) { moves.append(.armCircles) }
        if groups.contains(.chest) { moves.append(.inclinePushUps) }
        if !groups.isDisjoint(with: [.back, .lowerBack, .core]) { moves.append(.catCow) }
        if !groups.isDisjoint(with: [.quads, .glutes]) { moves.append(.bodyweightSquats) }
        if !groups.isDisjoint(with: [.quads, .hamstrings, .glutes, .calves]) {
            moves.append(.hipCircles)
            moves.append(.legSwings)
        }
        return moves
    }

    /// Warm-up sets as (share of the working weight, reps): a light set, then a heavy one with few reps
    /// so it primes without tiring (SOURCES §7).
    static let scheme: [(share: Double, reps: Int)] = [(0.5, 8), (0.8, 4)]
    /// Warm-up loads snap down to this grid (kg).
    static let step = 2.5

    /// Warm-up sets before a working weight in kg. None when the weight is unknown or too light for a
    /// step below it to mean anything.
    static func sets(beforeWorkingWeight weight: Double?) -> [LoggedSet] {
        guard let weight, weight >= 2 * step else { return [] }
        var result: [LoggedSet] = []
        for (share, reps) in scheme {
            let load = (weight * share / step).rounded(.down) * step
            guard load > 0, load < weight, load != result.last?.weight else { continue }
            result.append(LoggedSet(kind: .warmup, weight: load, reps: reps))
        }
        return result
    }

    /// Indices of the entries that get warm-up sets: the first compound exercise for each main muscle
    /// group of the session. Later exercises for warmed-up groups, and isolation work, start straight away.
    static func entriesNeedingWarmup(_ exerciseIds: [String], catalog: TrainingCatalog) -> [Int] {
        var warmed: Set<MuscleGroup> = []
        var result: [Int] = []
        for (index, id) in exerciseIds.enumerated() {
            guard let ex = catalog.exercises[id], ex.isCompound else { continue }
            let groups = Set(ex.primary.map(\.group))
            if !groups.isSubset(of: warmed) { result.append(index) }
            warmed.formUnion(groups)
        }
        return result
    }
}
