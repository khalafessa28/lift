import Foundation
import Testing
@testable import Lift

@Suite("Watch set order and rest — SPEC phase 2W #2–3")
struct WorkoutCursorTests {
    func entry(_ id: String, kinds: [SetKind], rest: Int = 90, group: Int? = nil) -> LoggedEntry {
        LoggedEntry(exerciseId: id, plannedSets: kinds.filter { $0 == .working }.count, plannedRepsMin: 8, plannedReps: 12,
                    plannedRestSeconds: rest, sets: kinds.map { LoggedSet(kind: $0, weight: 50, reps: 10) },
                    supersetGroup: group)
    }

    func tick(_ w: inout LoggedWorkout, _ p: SetPosition) { w.entries[p.entry].sets[p.set].done = true }

    /// Ticks every set from the first, returning the order and the rest after each.
    func walk(_ workout: LoggedWorkout) -> [(SetPosition, Int)] {
        var w = workout
        var result: [(SetPosition, Int)] = []
        var position = WorkoutCursor.first(in: w)
        while let p = position {
            tick(&w, p)
            let next = WorkoutCursor.next(after: p, in: w)
            result.append((p, WorkoutCursor.rest(after: p, next: next, in: w)))
            position = next
        }
        return result
    }

    @Test func straightSetsInOrderWithWarmupBreathers() {
        let w = LoggedWorkout(startedAt: .now, entries: [
            entry("squat", kinds: [.warmup, .working, .working], rest: 120),
            entry("curl", kinds: [.working], rest: 60),
        ])
        let steps = walk(w)
        #expect(steps.map(\.0) == [.init(entry: 0, set: 0), .init(entry: 0, set: 1), .init(entry: 0, set: 2), .init(entry: 1, set: 0)])
        // Warm-up: a short breather (≤ 60 s); working: the plan's rest; nothing after the last set.
        #expect(steps.map(\.1) == [60, 120, 120, 0])
    }

    @Test func supersetsAlternateAndRestAfterTheRound() {
        let w = LoggedWorkout(startedAt: .now, entries: [
            entry("press", kinds: [.working, .working], rest: 90, group: 1),
            entry("row", kinds: [.working, .working], rest: 90, group: 1),
            entry("plank", kinds: [.working], rest: 45),
        ])
        let steps = walk(w)
        #expect(steps.map(\.0) == [.init(entry: 0, set: 0), .init(entry: 1, set: 0), .init(entry: 0, set: 1),
                                   .init(entry: 1, set: 1), .init(entry: 2, set: 0)])
        #expect(steps.map(\.1) == [0, 90, 0, 90, 0])
    }

    @Test func dropSetFollowsStraightAway() {
        let w = LoggedWorkout(startedAt: .now, entries: [entry("curl", kinds: [.working, .drop, .working], rest: 60)])
        let steps = walk(w)
        #expect(steps.map(\.0.set) == [0, 1, 2])
        #expect(steps.map(\.1) == [0, 60, 0])
    }

    @Test func skippedSetsAreFoundLater() {
        var w = LoggedWorkout(startedAt: .now, entries: [entry("a", kinds: [.working, .working]), entry("b", kinds: [.working])])
        // The owner ticked set 2 of "a" first.
        tick(&w, .init(entry: 0, set: 1))
        #expect(WorkoutCursor.next(after: .init(entry: 0, set: 1), in: w) == .init(entry: 0, set: 0))
        tick(&w, .init(entry: 0, set: 0))
        #expect(WorkoutCursor.next(after: .init(entry: 0, set: 0), in: w) == .init(entry: 1, set: 0))
    }

    @Test func restClockBuzzesAndAdjusts() {
        let now = Date(timeIntervalSince1970: 1000)
        let end = now.addingTimeInterval(90)
        #expect(RestClock.buzzes(end: end, now: now) == [now.addingTimeInterval(80), end])
        #expect(RestClock.buzzes(end: now.addingTimeInterval(5), now: now) == [now.addingTimeInterval(5)])
        #expect(RestClock.adjusted(end: end, by: 15, now: now) == now.addingTimeInterval(105))
        #expect(RestClock.adjusted(end: now.addingTimeInterval(10), by: -15, now: now) == now)
    }
}
