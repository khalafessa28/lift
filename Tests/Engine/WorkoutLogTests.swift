import Foundation
import Testing
@testable import Lift

@Suite("Workout log and warm-up — SPEC §5.1, owner's decision 2026-11-18")
struct WorkoutLogTests {
    func entry(_ sets: [LoggedSet], planned: Int = 3, repsMin: Int = 8) -> LoggedEntry {
        LoggedEntry(exerciseId: "Barbell_Squat", plannedSets: planned, plannedRepsMin: repsMin, plannedReps: 12,
                    plannedRestSeconds: 120, sets: sets)
    }

    func working(_ reps: Int?, done: Bool = true, weight: Double = 60) -> LoggedSet {
        LoggedSet(kind: .working, weight: weight, reps: reps, done: done)
    }

    @Test func everyPlannedSetAtTheBottomOfTheRangeIsAHit() {
        #expect(WorkoutLog.reading(of: entry([working(8), working(9), working(12)])) == .hit)
    }

    @Test func shortRepsUndoneOrMissingSetsAreAMiss() {
        #expect(WorkoutLog.reading(of: entry([working(8), working(7), working(8)])) == .miss)
        #expect(WorkoutLog.reading(of: entry([working(8), working(8), working(8, done: false)])) == .miss)
        #expect(WorkoutLog.reading(of: entry([working(10), working(10)])) == .miss)
        #expect(WorkoutLog.reading(of: entry([working(8), working(nil), working(8)])) == .miss)
    }

    @Test func warmupsAndExtraSetsAreIgnored() {
        let sets = [LoggedSet(kind: .warmup, weight: 30, reps: 2, done: true),
                    working(8), working(8), working(8),
                    LoggedSet(kind: .extra, weight: 60, reps: 3, done: true)]
        #expect(WorkoutLog.reading(of: entry(sets)) == .hit)
    }

    @Test func volumeStatusAndHardSetsSkipWarmups() {
        var workout = LoggedWorkout(startedAt: .now, entries: [
            entry([LoggedSet(kind: .warmup, weight: 30, reps: 8, done: true), working(10), working(10), working(8)]),
            entry([working(10, weight: 20), working(nil, done: false), working(nil, done: false)]),
        ])
        #expect(WorkoutLog.volume(workout) == 60 * 28 + 20 * 10)
        #expect(WorkoutLog.doneHardSets(workout) == 4)
        #expect(WorkoutLog.status(workout) == .partial)

        workout.entries[1].sets = [working(10), working(10), working(10)]
        #expect(WorkoutLog.status(workout) == .done)

        workout.entries = [entry([working(nil, done: false)])]
        #expect(WorkoutLog.status(workout) == .missed)
    }

    @Test func warmupSetsAreLighterSnappedAndUnique() {
        let sets = Warmup.sets(beforeWorkingWeight: 60)
        #expect(sets.map(\.weight) == [30, 47.5])
        #expect(sets.map(\.reps) == [8, 4])
        #expect(sets.allSatisfy { $0.kind == .warmup && !$0.done })
        // 10 kg: 5 and 7.5 (8 snaps down to 7.5).
        #expect(Warmup.sets(beforeWorkingWeight: 10).map(\.weight) == [5, 7.5])
        // Too light or unknown: no sets.
        #expect(Warmup.sets(beforeWorkingWeight: 4).isEmpty)
        #expect(Warmup.sets(beforeWorkingWeight: nil).isEmpty)
    }

    @Test func onlyTheFirstCompoundPerMuscleGroupWarmsUp() {
        let catalog = TrainingCatalog(exercises: [
            "squat": .init(primary: [.quadriceps], secondary: [.glutes], isCompound: true),
            "legPress": .init(primary: [.quadriceps], secondary: [], isCompound: true),
            "bench": .init(primary: [.chest], secondary: [.triceps], isCompound: true),
            "fly": .init(primary: [.chest], secondary: [], isCompound: false),
            "row": .init(primary: [.lats, .middleBack], secondary: [], isCompound: true),
        ])
        let order = ["fly", "squat", "legPress", "bench", "row", "unknown"]
        #expect(Warmup.entriesNeedingWarmup(order, catalog: catalog) == [1, 3, 4])
    }

    @Test func generalWarmupFollowsTheDaysMuscles() {
        #expect(Warmup.moves(for: [.chest, .back, .quads]) ==
                [.lightCardio, .armCircles, .inclinePushUps, .catCow, .bodyweightSquats, .hipCircles, .legSwings])
        #expect(Warmup.moves(for: [.arms]) == [.lightCardio, .armCircles])
        #expect(Warmup.moves(for: []) == [.lightCardio])
    }
}
