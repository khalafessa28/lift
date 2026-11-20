import Foundation

/// The plan's target for one exercise.
struct PlanTarget: Equatable, Sendable {
    var sets: Int
    var repsMin: Int
    var reps: Int
}

/// Why the next target is what it is (SPEC §5.5). The UI turns it into a sentence.
enum ProgressionReason: Equatable, Sendable {
    /// Nothing logged yet: this session sets the baseline.
    case firstTime
    /// Sets were ticked without a weight, so there is nothing to build on.
    case noWeightYet
    /// The plan's sets or reps changed since last time: start from the new target at the same weight.
    case planChanged
    /// Every planned set reached the top of the range: add this many kg, reps back to the bottom.
    case addWeight(Double)
    /// Same weight, one more rep per set (double progression).
    case addReps
    /// Last time fell short; same weight, same goal. `stalls` sessions in a row without progress.
    case hold(stalls: Int)
    /// Stuck `ProgressionRules.stallsBeforeDeload` sessions in a row: back off and build up again.
    case deload(from: Double, to: Double)
    /// Bodyweight: one more rep per set.
    case bodyweightAddRep
    /// Bodyweight: every set at the top of the range, so one more set (now this many), reps to the bottom.
    case bodyweightAddSet(Int)
    /// Bodyweight: the most sets at the top of the range; time for weight or a harder variation.
    case bodyweightMaxed
}

/// The next session's target for one exercise.
struct Prescription: Equatable, Sendable {
    var sets: Int
    /// kg; nil when the owner should pick it (first time, bodyweight).
    var weight: Double?
    /// Target reps per set, `sets` long.
    var reps: [Int]
    var reason: ProgressionReason
}

/// Double progression with deloads (SPEC §5.1–5.5): rep range at a fixed weight; one more rep each
/// session; every set at the top → more weight and back to the bottom; three sessions in a row without
/// progress at a weight → 10% lighter. Bodyweight exercises add reps, then sets (§5.4).
enum Progression {
    static let stallsBeforeDeload = 3
    static let deloadFactor = 0.90
    static let maxBodyweightSets = 6

    /// SPEC §5.2: 5 kg for lower-body and back lifts, 2.5 kg for everything else.
    static func increment(for groups: Set<MuscleGroup>) -> Double {
        groups.isDisjoint(with: [.quads, .hamstrings, .glutes, .calves, .back, .lowerBack]) ? 2.5 : 5
    }

    /// Rounds down to the increment grid (deloads).
    static func roundDown(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        return (value / step + 1e-9).rounded(.down) * step
    }

    /// `history` is this exercise's past entries, newest first. Entries flagged
    /// `excludeFromProgression` and entries with no done working set are skipped.
    static func next(plan: PlanTarget, history: [LoggedEntry], increment: Double,
                     isBodyweight: Bool = false) -> Prescription {
        let sets = max(plan.sets, 1)
        let low = max(plan.repsMin, 1)
        let high = max(plan.reps, low)
        let bottom = Array(repeating: low, count: sets)
        let sessions = history.filter { entry in
            !entry.excludeFromProgression && entry.workingSets.contains { $0.done }
        }
        guard let last = sessions.first else {
            return Prescription(sets: sets, weight: nil, reps: bottom, reason: .firstTime)
        }
        let done = last.workingSets.filter(\.done)
        let lastWeight = done.compactMap(\.weight).first { $0 > 0 }

        if isBodyweight && lastWeight == nil {
            return bodyweight(plan: PlanTarget(sets: sets, repsMin: low, reps: high), last: done)
        }

        let samePlan = last.plannedSets == plan.sets && last.plannedRepsMin == plan.repsMin && last.plannedReps == plan.reps
        guard samePlan else {
            return Prescription(sets: sets, weight: lastWeight, reps: bottom, reason: .planChanged)
        }
        guard let weight = lastWeight else {
            return Prescription(sets: sets, weight: nil, reps: nextReps(done, sets: sets, low: low, high: high),
                                reason: .noWeightYet)
        }

        // Every planned set done at the top of the range, all at this weight → more weight.
        let planned = Array(last.workingSets.prefix(sets))
        let allTop = planned.count == sets && planned.allSatisfy {
            $0.done && ($0.reps ?? 0) >= high && ($0.weight ?? weight) >= weight
        }
        if allTop {
            return Prescription(sets: sets, weight: weight + increment, reps: bottom, reason: .addWeight(increment))
        }

        let stalls = stallCount(sessions, weight: weight)
        if stalls >= stallsBeforeDeload {
            let lighter = max(roundDown(weight * deloadFactor, step: increment), 0)
            return Prescription(sets: sets, weight: lighter, reps: bottom, reason: .deload(from: weight, to: lighter))
        }
        // Stuck: aim one rep past the best session at this weight, not past a session that fell apart.
        let base = stalls > 0 ? bestSession(sessions, weight: weight) ?? done : done
        let reps = nextReps(base, sets: sets, low: low, high: high)
        return Prescription(sets: sets, weight: weight, reps: reps,
                            reason: stalls > 0 ? .hold(stalls: stalls) : .addReps)
    }

    /// One more rep than last time per set, within the range; missing sets copy the last one.
    private static func nextReps(_ done: [LoggedSet], sets: Int, low: Int, high: Int) -> [Int] {
        (0..<sets).map { i in
            guard !done.isEmpty else { return low }
            let previous = done[min(i, done.count - 1)].reps ?? low
            return min(max(previous + 1, low), high)
        }
    }

    /// Sessions in a row, newest first, at `weight` that did not beat the best total reps of an earlier
    /// session at that weight. The first session at a weight sets the baseline and is not a stall.
    static func stallCount(_ sessions: [LoggedEntry], weight: Double) -> Int {
        let atWeight = sessions.prefix { entry in
            entry.workingSets.filter(\.done).compactMap(\.weight).first { $0 > 0 } == weight
        }
        let totals = atWeight.map { $0.workingSets.filter(\.done).reduce(0) { $0 + ($1.reps ?? 0) } }
        var stalls = 0
        for (i, total) in totals.enumerated() {
            let earlier = totals.dropFirst(i + 1)
            guard let best = earlier.max(), total <= best else { break }
            stalls += 1
        }
        return stalls
    }

    /// Done working sets of the session with the most total reps among the latest run at `weight`.
    private static func bestSession(_ sessions: [LoggedEntry], weight: Double) -> [LoggedSet]? {
        sessions.prefix { entry in
            entry.workingSets.filter(\.done).compactMap(\.weight).first { $0 > 0 } == weight
        }
        .map { $0.workingSets.filter(\.done) }
        .max { $0.reduce(0) { $0 + ($1.reps ?? 0) } < $1.reduce(0) { $0 + ($1.reps ?? 0) } }
    }

    /// SPEC §5.4: +1 rep per set; at the top → add a set (up to 6) and go back to the bottom.
    private static func bodyweight(plan: PlanTarget, last: [LoggedSet]) -> Prescription {
        let lastSets = max(last.count, plan.sets)
        let allTop = last.count >= lastSets && last.allSatisfy { ($0.reps ?? 0) >= plan.reps }
        if allTop {
            if lastSets < maxBodyweightSets {
                let sets = lastSets + 1
                return Prescription(sets: sets, weight: nil, reps: Array(repeating: plan.repsMin, count: sets),
                                    reason: .bodyweightAddSet(sets))
            }
            return Prescription(sets: lastSets, weight: nil, reps: Array(repeating: plan.reps, count: lastSets),
                                reason: .bodyweightMaxed)
        }
        return Prescription(sets: lastSets, weight: nil,
                            reps: nextReps(last, sets: lastSets, low: plan.repsMin, high: plan.reps),
                            reason: .bodyweightAddRep)
    }
}
