import Foundation
import SwiftData
import Testing
@testable import Lift

@MainActor
@Suite("Watch plan from the phone — SPEC phase 2W #1")
struct WatchPlanBuilderTests {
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

    let catalog = TrainingCatalog(exercises: [
        "Barbell_Squat": .init(primary: [.quadriceps], secondary: [.glutes], isCompound: true),
        "Leg_Extensions": .init(primary: [.quadriceps], secondary: [], isCompound: false),
    ])

    /// 2026-11-15 is a Sunday (weekday 1).
    func at(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    @discardableResult
    func makePlan() -> PlanDay {
        training.save(PlanDraft(name: "Legs", source: .manual, days: [
            .init(weekday: 1, kind: .gym, title: "A", items: [
                .init(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
                .init(exerciseId: "Leg_Extensions", sets: 2, repsMin: 10, reps: 15, restSeconds: 60, supersetGroup: 1),
            ]),
            .init(weekday: 4, kind: .cardio, title: "", cardioMinutes: 30),
        ])).sortedDays[0]
    }

    func builder() -> WatchPlanBuilder {
        WatchPlanBuilder(training: training, workouts: workouts, catalog: catalog,
                         title: { $0.title.isEmpty ? $0.kind.rawValue : $0.title }, name: { "name:\($0)" },
                         unit: .kg, calendar: calendar)
    }

    func logSquat(day: Int, weight: Double, reps: [Int]) {
        workouts.insert(LoggedWorkout(startedAt: at(day: day, hour: 18), endedAt: at(day: day, hour: 19), title: "A", entries: [
            .init(exerciseId: "Barbell_Squat", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                  sets: reps.map { LoggedSet(kind: .working, weight: weight, reps: $0, done: true) }),
        ]))
    }

    @Test func todaysSessionIsExactlyWhatStartingTheWorkoutGives() throws {
        let day = makePlan()
        logSquat(day: 8, weight: 60, reps: [10, 9, 8])
        let now = at(day: 15, hour: 17)
        let plan = builder().plan(now: now)
        let session = try #require(plan.day(on: now, calendar: calendar)?.sessions.first)
        #expect(session.title == "A")
        #expect(session.minutes == WeeklyVolume.minutes(of: training.draft(of: day)))
        #expect(session.exercises.map(\.name) == ["name:Barbell_Squat", "name:Leg_Extensions"])
        #expect(session.exercises[0].best?.weight == 60)
        #expect(session.exercises[1].best == nil)

        let started = workouts.start(from: day, title: "A", catalog: catalog, now: now)
        #expect(session.exercises.map(\.entry) == workouts.record(of: started).entries)
    }

    @Test func coversTheWeekWithRestDaysAndTheNextSession() throws {
        makePlan()
        let wednesday = at(day: 18, hour: 9)
        let plan = builder().plan(now: wednesday)
        #expect(plan.days.count == WatchPlan.daysAhead)
        #expect(plan.days.map(\.weekday) == [4, 5, 6, 7, 1, 2, 3])
        let today = try #require(plan.day(on: wednesday, calendar: calendar))
        #expect(today.sessions.map(\.kind) == [.cardio])
        #expect(today.sessions[0].minutes == 30)
        #expect(today.sessions[0].exercises.isEmpty)
        let next = try #require(plan.next(after: wednesday, calendar: calendar))
        #expect(next.day.weekday == 1)
        #expect(next.session.exercises.count == 2)
    }

    @Test func followsPlanEditsAndMarksTheLoggedWorkout() throws {
        let day = makePlan()
        let now = at(day: 15, hour: 17)
        training.update(day.sortedItems[0], sets: 4, repsMin: 6, reps: 10, restSeconds: 150)
        var session = try #require(builder().plan(now: now).day(on: now, calendar: calendar)?.sessions.first)
        #expect(session.exercises[0].entry.workingSets.count == 4)
        #expect(session.exercises[0].entry.plannedRestSeconds == 150)
        #expect(!session.logged)

        let workout = workouts.start(from: day, title: "A", catalog: catalog, now: now)
        workouts.finish(workout, training: training, now: at(day: 15, hour: 18))
        session = try #require(builder().plan(now: at(day: 15, hour: 19)).day(on: now, calendar: calendar)?.sessions.first)
        #expect(session.logged)
    }
}

@MainActor
@Suite("Workouts from the watch — SPEC phase 2W #5")
struct WatchImportTests {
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

    func at(hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: hour))! }

    func payload(id: UUID = UUID(), done: Bool = true) -> WatchWorkoutPayload {
        WatchWorkoutPayload(id: id, workout: LoggedWorkout(startedAt: at(hour: 18), endedAt: at(hour: 19), planDayId: "A", title: "A", entries: [
            .init(exerciseId: "Barbell_Squat", plannedSets: 2, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                  sets: [LoggedSet(kind: .working, weight: 60, reps: 10, done: done), LoggedSet(kind: .working, weight: 60, reps: 9, done: done)]),
        ]), healthWorkoutId: "HK-1")
    }

    @Test func storedOnceWithItsHealthWorkoutAndCheckIn() throws {
        let p = payload()
        let workout = try #require(workouts.importFromWatch(p, training: training))
        #expect(workout.isFinished && workout.healthWorkoutId == "HK-1" && workout.watchWorkoutId == p.id.uuidString)
        #expect(workouts.record(of: workout).entries == p.workout.entries)
        // Phone-side Health saving skips it: it already has a Health workout.
        #expect(HealthSync.workoutToSave(workout) == nil)
        #expect(training.checkIns(on: at(hour: 0)).map(\.status) == [.done])
        // The same workout arriving again changes nothing.
        #expect(workouts.importFromWatch(p, training: training) == nil)
        #expect(workouts.finished().count == 1)
        #expect(training.checkIns(on: at(hour: 0)).count == 1)
    }

    @Test func workoutsSavedByTheWatchCountAsOwn() {
        #expect(HealthSync.isOwnSource("dev.personal.lift.63npnk.watchkitapp", own: "dev.personal.lift.63npnk"))
        #expect(HealthSync.isOwnSource("dev.personal.lift.63npnk", own: "dev.personal.lift.63npnk"))
        #expect(!HealthSync.isOwnSource("dev.personal.lift.63npnkx", own: "dev.personal.lift.63npnk"))
        #expect(!HealthSync.isOwnSource("com.apple.health", own: "dev.personal.lift.63npnk"))
        #expect(!HealthSync.isOwnSource(nil, own: "dev.personal.lift.63npnk"))
    }

    @Test func replacesAnUntouchedPhoneWorkoutForTheSameSession() throws {
        let started = Workout(startedAt: at(hour: 17), planDayId: "A", title: "A")
        container.mainContext.insert(started)
        #expect(workouts.active() != nil)
        workouts.importFromWatch(payload(), training: training)
        #expect(workouts.active() == nil)
        #expect(workouts.all().count == 1)
    }

    @Test func keepsAPhoneWorkoutWithTickedSets() throws {
        let other = workouts.insert(LoggedWorkout(startedAt: at(hour: 17), planDayId: "A", title: "A", entries: [
            .init(exerciseId: "Barbell_Squat", plannedSets: 1, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                  sets: [LoggedSet(kind: .working, weight: 60, reps: 10, done: true)]),
        ]))
        #expect(!other.isFinished)
        workouts.importFromWatch(payload(), training: training)
        #expect(workouts.all().count == 2)
        #expect(workouts.active() === other)
    }
}
