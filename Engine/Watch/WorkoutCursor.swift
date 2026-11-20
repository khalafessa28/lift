import Foundation

/// A set in a workout: entry index, then set index inside it.
struct SetPosition: Codable, Hashable, Sendable {
    var entry: Int
    var set: Int
}

/// Which set comes next on the watch and how long to rest before it (SPEC phase 2W #2–3). Supersets go
/// round the group (A1, B1, A2, B2…) with no rest until the last exercise of the round; a drop set follows
/// straight away; otherwise sets go in order and exercises one after another.
enum WorkoutCursor {
    /// The first set not done yet, in workout order.
    static func first(in workout: LoggedWorkout) -> SetPosition? {
        for (e, entry) in workout.entries.enumerated() {
            if let s = entry.sets.firstIndex(where: { !$0.done }) { return SetPosition(entry: e, set: s) }
        }
        return nil
    }

    /// The set to do after `position` was ticked; nil when everything is done.
    static func next(after position: SetPosition, in workout: LoggedWorkout) -> SetPosition? {
        let entries = workout.entries
        guard entries.indices.contains(position.entry) else { return first(in: workout) }
        let groups = entries.map(\.supersetGroup)
        let labels = SetFlow.supersetLabels(groups)
        func firstUndone(_ e: Int) -> SetPosition? {
            entries[e].sets.firstIndex { !$0.done }.map { SetPosition(entry: e, set: $0) }
        }
        let current = entries[position.entry]
        // A drop set right after this one comes first.
        let following = position.set + 1
        if current.sets.indices.contains(following), current.sets[following].kind == .drop, !current.sets[following].done {
            return SetPosition(entry: position.entry, set: following)
        }
        if labels[position.entry] != nil, let group = groups[position.entry] {
            let members = groups.indices.filter { groups[$0] == group }
            // Warm-ups of a superset exercise are done before the round starts.
            if current.sets[position.set].kind == .warmup, let own = firstUndone(position.entry),
               current.sets[own.set].kind == .warmup {
                return own
            }
            let later = members.filter { $0 > position.entry }
            let earlier = members.filter { $0 <= position.entry }
            for e in later + earlier { if let p = firstUndone(e) { return p } }
        } else if let own = firstUndone(position.entry) {
            return own
        }
        return first(in: workout)
    }

    /// Seconds of rest after ticking `position`, given what comes next.
    static func rest(after position: SetPosition, next: SetPosition?, in workout: LoggedWorkout) -> Int {
        guard let next, workout.entries.indices.contains(position.entry) else { return 0 }
        let entry = workout.entries[position.entry]
        let kind = entry.sets.indices.contains(position.set) ? entry.sets[position.set].kind : .working
        let nextSet = workout.entries[next.entry].sets[next.set]
        let nextIsDrop = next.entry == position.entry && nextSet.kind == .drop
        let groups = workout.entries.map(\.supersetGroup)
        let sameRound = SetFlow.supersetLabels(groups)[position.entry] != nil
            && groups[next.entry] == groups[position.entry] && next.entry > position.entry
        return SetFlow.rest(after: kind, nextIsDrop: nextIsDrop, partnerFollows: sameRound,
                            plannedRest: entry.plannedRestSeconds)
    }
}

/// Rest timer maths for the watch (SPEC phase 2W #3): a buzz `warning` seconds before the end and one at
/// the end; ±15 s adjusts the end, never before now.
enum RestClock {
    static let warning: TimeInterval = 10
    static let adjustStep: TimeInterval = 15

    static func adjusted(end: Date, by seconds: TimeInterval, now: Date) -> Date {
        max(end.addingTimeInterval(seconds), now)
    }

    /// The moments to buzz for a rest ending at `end`: the warning (if still ahead) and the end.
    static func buzzes(end: Date, now: Date) -> [Date] {
        let warn = end.addingTimeInterval(-warning)
        return (warn > now ? [warn] : []) + (end > now ? [end] : [])
    }
}
