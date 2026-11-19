import Foundation
import Testing
@testable import Lift

@Suite("Logging on the watch and sending it back — SPEC phase 2W #2, #5, #6")
struct WatchWorkoutTests {
    func session() -> WatchPlan.Session {
        let squat = LoggedEntry(exerciseId: "squat", plannedSets: 2, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                                sets: [LoggedSet(kind: .warmup, weight: 30, reps: 8),
                                       LoggedSet(kind: .working, weight: 60, reps: 10),
                                       LoggedSet(kind: .working, weight: 60, reps: 10)])
        let curl = LoggedEntry(exerciseId: "curl", plannedSets: 1, plannedRepsMin: 10, plannedReps: 15, plannedRestSeconds: 60,
                               sets: [LoggedSet(kind: .working, weight: nil, reps: 10)])
        return WatchPlan.Session(planDayId: "A", kind: .gym, title: "Full body A", exercises: [
            .init(name: "Squat", entry: squat, best: nil, history: [LoggedSet(kind: .working, weight: 60, reps: 9, done: true)]),
            .init(name: "Curl", entry: curl, best: nil, history: nil),
        ])
    }

    @Test func startsAtTheFirstSetAndRestsAfterTicking() {
        let now = Date(timeIntervalSince1970: 0)
        var w = ActiveWorkout(session: session(), now: now)
        #expect(w.workout.startedAt == now && w.workout.planDayId == "A" && w.names == ["Squat", "Curl"])
        #expect(w.position == SetPosition(entry: 0, set: 0))
        #expect(w.complete(SetPosition(entry: 0, set: 0), now: now) == 60)
        #expect(w.restEnd == now.addingTimeInterval(60))
        #expect(w.position == SetPosition(entry: 0, set: 1))
        w.complete(SetPosition(entry: 0, set: 1), now: now)
        w.complete(SetPosition(entry: 0, set: 2), now: now)
        #expect(w.position == SetPosition(entry: 1, set: 0))
        // The last set: nothing to rest for.
        #expect(w.complete(SetPosition(entry: 1, set: 0), now: now) == 0)
        #expect(w.restEnd == nil && w.isAllDone)
    }

    @Test func aChangedWeightCarriesToLaterSets() {
        var w = ActiveWorkout(session: session(), now: .now)
        w.update(SetPosition(entry: 0, set: 1), weight: 62.5, reps: 10)
        #expect(w.workout.entries[0].sets.map(\.weight) == [30, 62.5, 62.5])
        // A warm-up change stays on the warm-up.
        w.update(SetPosition(entry: 0, set: 0), weight: 35, reps: 8)
        #expect(w.workout.entries[0].sets.map(\.weight) == [35, 62.5, 62.5])
    }

    @Test func extraAndDropSets() {
        var w = ActiveWorkout(session: session(), now: .now)
        w.addSet(to: 0, kind: .drop)
        #expect(w.workout.entries[0].sets.last == LoggedSet(kind: .drop, weight: 47.5, reps: 10))
        #expect(w.position == SetPosition(entry: 0, set: 3))
        w.addSet(to: 1, kind: .working)
        #expect(w.workout.entries[1].sets.count == 2)
        #expect(w.workout.entries[1].sets.last?.reps == 10)
    }

    @Test func recordSetsGiveTheSameRecordsAsTheWholeHistory() {
        let history = [
            LoggedEntry(exerciseId: "x", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 90,
                        sets: [60, 60, 62.5, 50, 50, 50].enumerated().map { i, kg in
                            LoggedSet(kind: .working, weight: kg, reps: [10, 8, 6, 15, 12, 9][i], done: true) }),
        ]
        let compact = Strength.recordSets(in: history)
        #expect(compact.count < history[0].sets.count)
        let all = history.flatMap(Strength.countingSets)
        for kg in stride(from: 45.0, through: 70, by: 2.5) {
            for reps in [1, 5, 8, 10, 11, 12, 13, 16] {
                let set = LoggedSet(kind: .working, weight: kg, reps: reps, done: true)
                #expect(Strength.records(of: set, against: compact) == Strength.records(of: set, against: all), "\(kg) × \(reps)")
            }
        }
    }

    @Test func payloadRoundTripsOnlyWhenFinished() throws {
        var w = ActiveWorkout(session: session(), now: Date(timeIntervalSince1970: 100))
        var payload = WatchWorkoutPayload(id: w.id, workout: w.workout, healthWorkoutId: "HK1")
        #expect(WatchWorkoutPayload.decode(try payload.encoded()) == nil)
        w.workout.endedAt = Date(timeIntervalSince1970: 3000)
        payload.workout = w.workout
        #expect(WatchWorkoutPayload.decode(try payload.encoded()) == payload)
    }
}

@Suite("Records on the watch — SPEC phase 2W #6")
struct WatchRecordTests {
    @Test func recordsAgainstPastAndThisSession() {
        let entry = LoggedEntry(exerciseId: "squat", plannedSets: 2, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 90,
                                sets: [LoggedSet(kind: .working, weight: 62.5, reps: 8), LoggedSet(kind: .working, weight: 62.5, reps: 8)])
        let session = WatchPlan.Session(planDayId: "A", kind: .gym, title: "A", exercises: [
            .init(name: "Squat", entry: entry, best: nil, history: [LoggedSet(kind: .working, weight: 60, reps: 10, done: true)]),
        ])
        var w = ActiveWorkout(session: session, now: .now)
        // 62.5 kg is heavier than ever; 62.5 × 8 → 79.2 < 60 × 10 → 80, so no 1RM record.
        #expect(w.records(completing: SetPosition(entry: 0, set: 0)) == [.heaviest])
        w.complete(SetPosition(entry: 0, set: 0), now: .now)
        // Same weight and reps again: nothing new.
        #expect(w.records(completing: SetPosition(entry: 0, set: 1)).isEmpty)
        // First time ever: no records.
        var fresh = session
        fresh.exercises[0].history = []
        #expect(ActiveWorkout(session: fresh, now: .now).records(completing: SetPosition(entry: 0, set: 0)).isEmpty)
    }
}
