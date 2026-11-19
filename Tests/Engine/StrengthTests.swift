import Foundation
import Testing
@testable import Lift

@Suite("Estimated 1RM and records — SPEC §6, phase 2 #2–3")
struct StrengthTests {
    func set(_ weight: Double?, _ reps: Int?, done: Bool = true, kind: SetKind = .working) -> LoggedSet {
        LoggedSet(kind: kind, weight: weight, reps: reps, done: done)
    }

    func entry(_ sets: [LoggedSet]) -> LoggedEntry {
        LoggedEntry(exerciseId: "x", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 90, sets: sets)
    }

    @Test func epleyWithLimits() {
        #expect(Strength.estimatedMax(weight: 100, reps: 1) == 100)
        #expect(Strength.estimatedMax(weight: 60, reps: 10) == 80)
        #expect(Strength.estimatedMax(weight: 62.5, reps: 8) == 79.2)
        #expect(Strength.estimatedMax(weight: 60, reps: 13) == nil)
        #expect(Strength.estimatedMax(weight: 0, reps: 5) == nil)
        #expect(Strength.estimatedMax(weight: nil, reps: 5) == nil)
        #expect(Strength.estimatedMax(weight: 60, reps: 0) == nil)
    }

    @Test func firstSessionIsTheBaseline() {
        #expect(Strength.records(of: set(60, 10), against: []) == [])
        // Warm-ups and undone sets in the past do not count as a baseline.
        #expect(Strength.records(of: set(60, 10), against: [set(30, 8, kind: .warmup), set(60, 10, done: false)]) == [])
    }

    @Test func heavierWeightMoreRepsAndBetterEstimate() {
        let past = [set(60, 10), set(60, 9)]
        #expect(Strength.records(of: set(62.5, 8), against: past) == [.heaviest])
        #expect(Strength.records(of: set(62.5, 10), against: past) == [.heaviest, .estimatedMax])
        #expect(Strength.records(of: set(60, 11), against: past) == [.repsAtWeight, .estimatedMax])
        #expect(Strength.records(of: set(60, 10), against: past) == [])
        // More reps at a lighter weight never lifted before is not a reps record.
        #expect(Strength.records(of: set(50, 12), against: past) == [])
        #expect(Strength.records(of: set(50, 12), against: past + [set(50, 11)]) == [.repsAtWeight])
        // Warm-up sets are never records.
        #expect(Strength.records(of: set(100, 5, kind: .warmup), against: past) == [])
    }

    @Test func recordsWithinASessionCompareWithTheSetsBefore() {
        let history = [entry([set(60, 10), set(60, 10), set(60, 9)])]
        let today = entry([set(30, 8, kind: .warmup), set(62.5, 8), set(65, 6), set(65, 6), set(65, 7, done: false)])
        let found = Strength.records(in: today, history: history)
        #expect(found[0] == [])
        #expect(found[1] == [.heaviest])
        #expect(found[2] == [.heaviest])
        // Same as the set before: no record.
        #expect(found[3] == [])
        // Not done yet but would beat it (65 × 7 ≈ 80.2 > 80): shown when ticked.
        #expect(found[4] == [.repsAtWeight, .estimatedMax])
    }

    @Test func seriesIsOldestFirstWithTheBestSetPerDay() {
        let d1 = Date(timeIntervalSince1970: 0)
        let d2 = Date(timeIntervalSince1970: 86_400 * 3)
        let points = Strength.series([
            (d2, entry([set(65, 8), set(65, 6)])),
            (d1, entry([set(60, 10), set(30, 8, kind: .warmup)])),
            (d1, entry([set(nil, 10)])),
        ])
        #expect(points == [StrengthPoint(date: d1, estimatedMax: 80, heaviest: 60),
                           StrengthPoint(date: d2, estimatedMax: 82.3, heaviest: 65)])
    }

    @Test func strengthTrendAveragesExercisesWithEnoughSpan() {
        let now = Date(timeIntervalSince1970: 86_400 * 100)
        func p(_ daysAgo: Double, _ max: Double) -> StrengthPoint {
            StrengthPoint(date: now.addingTimeInterval(-86_400 * daysAgo), estimatedMax: max, heaviest: max)
        }
        let squat = [p(42, 100), p(21, 104), p(0, 110)]          // +10 %
        let bench = [p(28, 80), p(0, 78)]                         // −2.5 %
        let tooShort = [p(10, 50), p(0, 60)]                      // under 14 days: ignored
        let tooOld = [p(90, 40), p(70, 50)]                       // outside 56 days: ignored
        let t = Strength.trend([squat, bench, tooShort, tooOld], asOf: now)!
        #expect(t.exercises == 2)
        #expect(t.improved == 1)
        #expect(t.averagePercent == 3.8)                          // (10 − 2.5) / 2 = 3.75
        #expect(Strength.trend([tooShort, tooOld], asOf: now) == nil)
        #expect(Strength.trend([], asOf: now) == nil)
    }
}

