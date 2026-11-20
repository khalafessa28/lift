import Foundation
import Testing
@testable import Lift

@Suite("Next set for the rest Live Activity — SPEC phase 3 #2")
struct NextSetTests {
    func entry(_ id: String, kinds: [SetKind]) -> LoggedEntry {
        LoggedEntry(exerciseId: id, plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 90,
                    sets: kinds.enumerated().map { LoggedSet(kind: $1, weight: 40 + Double($0) * 10, reps: 10 - $0) })
    }

    @Test func warmupsAreNamedAndWorkingSetsCountedAmongThemselves() {
        var w = LoggedWorkout(startedAt: .now, entries: [
            entry("squat", kinds: [.warmup, .working, .working, .working]),
            entry("curl", kinds: [.working]),
        ])
        w.entries[0].sets[0].done = true
        let afterWarmup = NextSet.after(entry: 0, set: 0, in: w)
        #expect(afterWarmup == NextSet(exerciseId: "squat", kind: .working, number: 1, count: 3, weightKg: 50, reps: 9))

        // Skipping the warm-up: the next set is the warm-up, named as such (no number).
        var skipped = LoggedWorkout(startedAt: .now, entries: [entry("squat", kinds: [.warmup, .working, .working])])
        skipped.entries[0].sets[1].done = true
        #expect(NextSet.after(entry: 0, set: 1, in: skipped)?.kind == .warmup)
        #expect(NextSet.after(entry: 0, set: 1, in: skipped)?.number == nil)

        // Last set of the exercise: the next exercise; after the very last set, nothing.
        for s in 1...3 { w.entries[0].sets[s].done = true }
        #expect(NextSet.after(entry: 0, set: 3, in: w)?.exerciseId == "curl")
        w.entries[1].sets[0].done = true
        #expect(NextSet.after(entry: 1, set: 0, in: w) == nil)
    }
}
