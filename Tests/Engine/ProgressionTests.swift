import Foundation
import Testing
@testable import Lift

@Suite("Progression engine — SPEC §5")
struct ProgressionTests {
    let plan = PlanTarget(sets: 3, repsMin: 8, reps: 12)

    /// A past entry at one weight with these reps per working set (all done).
    func session(_ weight: Double?, _ reps: [Int], plan: PlanTarget? = nil, warmup: Bool = false,
                 excluded: Bool = false) -> LoggedEntry {
        let p = plan ?? self.plan
        var sets = reps.map { LoggedSet(kind: .working, weight: weight, reps: $0, done: true) }
        if warmup { sets.insert(LoggedSet(kind: .warmup, weight: 20, reps: 8, done: true), at: 0) }
        return LoggedEntry(exerciseId: "x", plannedSets: p.sets, plannedRepsMin: p.repsMin, plannedReps: p.reps,
                           plannedRestSeconds: 90, excludeFromProgression: excluded, sets: sets)
    }

    @Test func nothingLoggedSetsTheBaseline() {
        let next = Progression.next(plan: plan, history: [], increment: 2.5)
        #expect(next == Prescription(sets: 3, weight: nil, reps: [8, 8, 8], reason: .firstTime))
    }

    @Test func oneMoreRepPerSetWithinTheRange() {
        let next = Progression.next(plan: plan, history: [session(60, [10, 9, 12])], increment: 5)
        #expect(next.weight == 60)
        #expect(next.reps == [11, 10, 12])
        #expect(next.reason == .addReps)
    }

    @Test func everySetAtTheTopAddsWeightAndResetsReps() {
        let next = Progression.next(plan: plan, history: [session(60, [12, 12, 12], warmup: true)], increment: 5)
        #expect(next == Prescription(sets: 3, weight: 65, reps: [8, 8, 8], reason: .addWeight(5)))
    }

    @Test func shortRepsHoldAndThreeStallsDeload() {
        // Baseline 60 × 30 total, then two sessions that do not beat it.
        let history = [session(60, [10, 10, 9]), session(60, [10, 10, 10]), session(60, [10, 10, 10])]
        let hold = Progression.next(plan: plan, history: history, increment: 5)
        #expect(hold.weight == 60)
        #expect(hold.reason == .hold(stalls: 2))
        // One past the best session at this weight (10, 10, 10), not the last one.
        #expect(hold.reps == [11, 11, 11])

        let stuck = [session(60, [9, 9, 9])] + history
        let deload = Progression.next(plan: plan, history: stuck, increment: 5)
        // 60 × 0.9 = 54 → rounded down to the 5 kg grid = 50.
        #expect(deload == Prescription(sets: 3, weight: 50, reps: [8, 8, 8], reason: .deload(from: 60, to: 50)))
    }

    @Test func aSessionThatFellApartAimsPastTheBestOne() {
        // Only one set done last time: the target builds on the better session before it.
        let history = [session(60, [11]), session(60, [10, 9, 9])]
        let next = Progression.next(plan: plan, history: history, increment: 5)
        #expect(next.reason == .hold(stalls: 1))
        #expect(next.weight == 60)
        #expect(next.reps == [11, 10, 10])
    }

    @Test func beatingTheBestAtAWeightResetsTheStalls() {
        let history = [session(60, [11, 10, 10]), session(60, [10, 10, 9]), session(60, [10, 10, 10])]
        #expect(Progression.stallCount(history, weight: 60) == 0)
        #expect(Progression.next(plan: plan, history: history, increment: 5).reason == .addReps)
        // A change of weight ends a stall streak.
        let changed = [session(62.5, [8, 8, 8]), session(60, [9, 9, 9]), session(60, [10, 10, 10])]
        #expect(Progression.stallCount(changed, weight: 62.5) == 0)
    }

    @Test func missingSetsAreNotAHitAndOffGridWeightsJustAddTheStep() {
        let short = Progression.next(plan: plan, history: [session(60, [12, 12])], increment: 5)
        #expect(short.weight == 60)
        let sled = Progression.next(plan: plan, history: [session(61.3, [12, 12, 12])], increment: 2.5)
        #expect(sled.weight == 63.8)
    }

    @Test func aChangedPlanRestartsAtTheSameWeight() {
        let old = PlanTarget(sets: 2, repsMin: 10, reps: 15)
        let next = Progression.next(plan: plan, history: [session(40, [15, 15], plan: old)], increment: 2.5)
        #expect(next == Prescription(sets: 3, weight: 40, reps: [8, 8, 8], reason: .planChanged))
    }

    @Test func excludedAndEmptySessionsAreSkipped() {
        var empty = session(60, [10, 10, 10])
        for i in empty.sets.indices { empty.sets[i].done = false }
        let history = [session(80, [12, 12, 12], excluded: true), empty, session(60, [10, 10, 10])]
        let next = Progression.next(plan: plan, history: history, increment: 5)
        #expect(next.weight == 60)
        #expect(next.reps == [11, 11, 11])
    }

    @Test func noWeightTypedKeepsTheWeightOpen() {
        let next = Progression.next(plan: plan, history: [session(nil, [9, 9, 9])], increment: 5)
        #expect(next == Prescription(sets: 3, weight: nil, reps: [10, 10, 10], reason: .noWeightYet))
    }

    @Test func bodyweightAddsRepsThenSetsUpToSix() {
        let reps = Progression.next(plan: plan, history: [session(nil, [9, 12, 8])], increment: 2.5, isBodyweight: true)
        #expect(reps == Prescription(sets: 3, weight: nil, reps: [10, 12, 9], reason: .bodyweightAddRep))

        let set = Progression.next(plan: plan, history: [session(nil, [12, 12, 12])], increment: 2.5, isBodyweight: true)
        #expect(set == Prescription(sets: 4, weight: nil, reps: [8, 8, 8, 8], reason: .bodyweightAddSet(4)))

        let maxed = Progression.next(plan: plan, history: [session(nil, Array(repeating: 12, count: 6))],
                                     increment: 2.5, isBodyweight: true)
        #expect(maxed.reason == .bodyweightMaxed)
        #expect(maxed.sets == 6)
    }

    @Test func incrementsFollowTheBodyPart() {
        #expect(Progression.increment(for: [.quads]) == 5)
        #expect(Progression.increment(for: [.back]) == 5)
        #expect(Progression.increment(for: [.chest]) == 2.5)
        #expect(Progression.increment(for: [.arms, .shoulders]) == 2.5)
        #expect(Progression.roundDown(54, step: 2.5) == 52.5)
    }
}
