import Foundation

/// A personal record a set can set (SPEC §4, phase 2 #2).
enum RecordKind: String, Codable, Sendable, CaseIterable, Hashable {
    /// The heaviest weight ever lifted for this exercise.
    case heaviest
    /// More reps than ever before at exactly this weight.
    case repsAtWeight
    /// The best estimated one-rep max.
    case estimatedMax
}

/// One point of an exercise's strength over time.
struct StrengthPoint: Equatable, Sendable {
    var date: Date
    /// Best estimated one-rep max that day, kg.
    var estimatedMax: Double
    /// Heaviest weight lifted that day, kg.
    var heaviest: Double
}

enum Strength {
    /// Above this many reps the formulas diverge too much (SPEC §6).
    static let maxRepsForEstimate = 12

    /// Epley: w × (1 + r / 30); a single rep is its own max; nil above 12 reps or without a weight.
    /// Rounded to 0.1 kg (SPEC §6).
    static func estimatedMax(weight: Double?, reps: Int?) -> Double? {
        guard let weight, weight > 0, let reps, reps >= 1, reps <= maxRepsForEstimate else { return nil }
        let value = reps == 1 ? weight : weight * (1 + Double(reps) / 30)
        return (value * 10).rounded() / 10
    }

    /// Sets that count: done, not warm-ups, with a weight and reps.
    static func countingSets(_ entry: LoggedEntry) -> [LoggedSet] {
        entry.sets.filter { $0.done && $0.kind != .warmup && ($0.weight ?? 0) > 0 && ($0.reps ?? 0) > 0 }
    }

    /// The records `set` beats, against `earlier` sets (all past sessions plus the sets before it in this
    /// one). Nothing is a record the first time an exercise is done: that session is the baseline.
    static func records(of set: LoggedSet, against earlier: [LoggedSet]) -> [RecordKind] {
        guard set.kind != .warmup, let weight = set.weight, weight > 0, let reps = set.reps, reps > 0 else { return [] }
        let past = earlier.filter { $0.done && $0.kind != .warmup && ($0.weight ?? 0) > 0 && ($0.reps ?? 0) > 0 }
        guard !past.isEmpty else { return [] }
        var result: [RecordKind] = []
        let heaviest = past.compactMap(\.weight).max() ?? 0
        if weight > heaviest { result.append(.heaviest) }
        // Reps at this exact weight: only when that weight was lifted before.
        let atWeight = past.filter { abs(($0.weight ?? 0) - weight) < 0.01 }.compactMap(\.reps)
        if let best = atWeight.max(), reps > best { result.append(.repsAtWeight) }
        if let mine = estimatedMax(weight: weight, reps: reps) {
            let best = past.compactMap { estimatedMax(weight: $0.weight, reps: $0.reps) }.max()
            if let best, mine > best { result.append(.estimatedMax) }
        }
        return result
    }

    /// Records per set of `entry`, in set order, against `history` (past entries of this exercise).
    static func records(in entry: LoggedEntry, history: [LoggedEntry]) -> [[RecordKind]] {
        var earlier = history.flatMap(countingSets)
        return entry.sets.map { set in
            let found = records(of: set, against: earlier)
            if set.done { earlier.append(set) }
            return found
        }
    }

    /// One point per session that has a counting set, oldest first. `sessions` pairs a date with the
    /// exercise's entry that day.
    static func series(_ sessions: [(date: Date, entry: LoggedEntry)]) -> [StrengthPoint] {
        sessions.compactMap { date, entry in
            let sets = countingSets(entry)
            guard let heaviest = sets.compactMap(\.weight).max() else { return nil }
            let best = sets.compactMap { estimatedMax(weight: $0.weight, reps: $0.reps) }.max()
            return StrengthPoint(date: date, estimatedMax: best ?? 0, heaviest: heaviest)
        }
        .filter { $0.estimatedMax > 0 }
        .sorted { $0.date < $1.date }
    }
}
