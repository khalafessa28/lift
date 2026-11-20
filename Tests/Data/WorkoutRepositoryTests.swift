import Foundation
import SwiftData
import Testing
@testable import Lift

@MainActor
@Suite("Workout repository — SPEC §3, phase 2 #1")
struct WorkoutRepositoryTests {
    let container: ModelContainer
    let training: TrainingRepository
    let workouts: WorkoutRepository
    let calendar: Calendar

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        calendar = c
        training = TrainingRepository(context: container.mainContext, calendar: c)
        workouts = WorkoutRepository(context: container.mainContext, calendar: c)
    }

    func at(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    let catalog = TrainingCatalog(exercises: [
        "Barbell_Squat": .init(primary: [.quadriceps], secondary: [.glutes], isCompound: true),
        "Leg_Extensions": .init(primary: [.quadriceps], secondary: [], isCompound: false),
    ])

    func gymDay() -> PlanDay {
        training.save(PlanDraft(name: "Legs", source: .manual, days: [
            .init(weekday: 1, kind: .gym, title: "A", items: [
                .init(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
                .init(exerciseId: "Leg_Extensions", sets: 2, repsMin: 10, reps: 15, restSeconds: 60),
            ]),
        ])).sortedDays[0]
    }

    @Test func firstWorkoutStartsFromThePlanWithoutWeights() throws {
        let day = gymDay()
        let workout = workouts.start(from: day, title: "A", catalog: catalog, now: at(day: 15, hour: 18))
        #expect(workouts.active() === workout)
        let squat = workout.sortedEntries[0]
        #expect((squat.plannedSets, squat.plannedRepsMin, squat.plannedReps, squat.plannedRestSeconds) == (3, 8, 12, 120))
        // No weight yet, so no warm-up sets; reps start at the bottom of the range.
        #expect(squat.sortedSets.map(\.kind) == [.working, .working, .working])
        #expect(squat.sortedSets.allSatisfy { $0.weight == nil && $0.reps == 8 })
        // Warm-ups can be added once a weight is typed; the first weight fills the empty sets after it.
        #expect(!workouts.addWarmups(to: squat))
        // Typing "62.5" into set 2 arrives as 6, 62, 62.5; set 3 follows each step.
        for value in [6, 62, 62.5] { workouts.setWeight(squat.sortedSets[1], value) }
        #expect(squat.sortedSets.map(\.weight) == [nil, 62.5, 62.5])
        // Set 1 fills nothing below that was set on purpose.
        workouts.setWeight(squat.sortedSets[0], 60)
        #expect(squat.sortedSets.map(\.weight) == [60, 62.5, 62.5])
        #expect(workouts.addWarmups(to: squat))
        #expect(squat.sortedSets.map(\.kind) == [.warmup, .warmup, .working, .working, .working])
        #expect(squat.sortedSets.map(\.order) == [0, 1, 2, 3, 4])
        #expect(!workouts.addWarmups(to: squat))
    }

    @Test func nextWorkoutFollowsTheEngineAndWarmsUpTheFirstCompoundOnly() throws {
        let day = gymDay()
        let first = workouts.start(from: day, title: "A", catalog: catalog, now: at(day: 15, hour: 18))
        for (i, set) in first.sortedEntries[0].sortedSets.enumerated() {
            set.weight = 60
            set.reps = [10, 9, 8][i]
            workouts.setDone(set, true, now: at(day: 15, hour: 18))
        }
        workouts.finish(first, training: training, now: at(day: 15, hour: 19))
        #expect(workouts.active() == nil)

        let next = workouts.start(from: day, title: "A", catalog: catalog, now: at(day: 22, hour: 18))
        let squat = next.sortedEntries[0]
        #expect(squat.sortedSets.map(\.kind) == [.warmup, .warmup, .working, .working, .working])
        // The engine asks for one more rep per set at the same weight (SPEC §5.3).
        #expect(squat.sortedSets.filter { $0.kind == .working }.map(\.reps) == [11, 10, 9])
        #expect(squat.sortedSets.filter { $0.kind == .working }.allSatisfy { $0.weight == 60 })
        #expect(squat.sortedSets.filter { $0.kind == .warmup }.map(\.weight) == [30, 47.5])
        // The isolation exercise was never done: no weight, no warm-up.
        #expect(next.sortedEntries[1].sortedSets.map(\.kind) == [.working, .working])
    }

    @Test func finishingRecordsTheCheckInAndKeepsTheOwnersRating() throws {
        let day = gymDay()
        training.checkIn(.init(date: at(day: 15, hour: 17), planDayId: day.dayId, kind: .gym, title: "A",
                               status: .done, effort: 8))
        let workout = workouts.start(from: day, title: "A", catalog: catalog, now: at(day: 15, hour: 18))
        let set = workout.sortedEntries[0].sortedSets[0]
        set.weight = 50
        workouts.setDone(set, true)
        workouts.finish(workout, training: training, now: at(day: 15, hour: 19))
        let rows = training.checkIns(on: at(day: 15, hour: 0))
        #expect(rows.count == 1)
        #expect(rows[0].status == .partial)
        #expect(rows[0].effort == 8)
    }

    @Test func addRemoveAndSwapSets() throws {
        let workout = workouts.start(from: gymDay(), title: "A", catalog: catalog, now: at(day: 15, hour: 18))
        let ext = workout.sortedEntries[1]
        ext.sortedSets[1].weight = 25
        let added = workouts.addSet(to: ext)
        #expect(added.weight == 25 && added.reps == 10 && added.order == 2)
        let drop = workouts.addSet(to: ext, kind: .drop)
        #expect(drop.weight == 20 && drop.reps == nil)
        workouts.remove(drop)
        workouts.remove(ext.sortedSets[0])
        #expect(ext.sortedSets.map(\.order) == [0, 1])

        ext.sortedSets[0].done = true
        workouts.swap(ext, to: "Barbell_Squat")
        #expect(ext.exerciseId == "Barbell_Squat")
        // A done set keeps what was lifted; the rest no longer carry the old exercise's weight.
        #expect(ext.sortedSets[0].weight == 25)
        #expect(ext.sortedSets[1].weight == nil)
    }

    @Test func recordRoundTripsThroughInsert() throws {
        let workout = workouts.start(from: gymDay(), title: "A", catalog: catalog, now: at(day: 15, hour: 18))
        workout.sortedEntries[0].sortedSets[0].weight = 60
        workouts.setDone(workout.sortedEntries[0].sortedSets[0], true)
        workout.sortedEntries[0].sortedSets[0].rir = 2
        workout.endedAt = at(day: 15, hour: 19)
        let record = workouts.record(of: workout)
        let copy = workouts.insert(record)
        #expect(workouts.record(of: copy) == record)
    }
}
