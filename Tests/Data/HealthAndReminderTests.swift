import Foundation
import SwiftData
import Testing
@testable import Lift

@Suite("ReminderRule — SPEC §12b")
struct ReminderRuleTests {
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func at(_ hour: Int) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour))!
    }

    let target = Macros(kcal: 2000, protein: 150, carbs: 220, fat: 60)

    /// Calories, protein, carbs and fat count alike: any one still well open is enough.
    @Test(arguments: [
        Macros(kcal: 600, protein: 10, carbs: 5, fat: 5),     // calories
        Macros(kcal: 100, protein: 40, carbs: 5, fat: 5),     // protein
        Macros(kcal: 100, protein: 10, carbs: 60, fat: 5),    // carbs
        Macros(kcal: 100, protein: 10, carbs: 5, fat: 15),    // fat
    ])
    func firesWhenAnyValueIsStillOpen(remaining: Macros) {
        #expect(ReminderRule.fireDate(enabled: true, hour: 20, remaining: remaining, target: target,
                                      now: at(14), calendar: utc) == at(20))
    }

    @Test(arguments: [
        (false, Macros(kcal: 600, protein: 40, carbs: 60, fat: 15), 14),   // disabled
        (true, Macros(kcal: 150, protein: 20, carbs: 30, fat: 8), 14),     // nothing really open
        (true, Macros(kcal: 600, protein: 40, carbs: 60, fat: 15), 21),    // time already passed
    ])
    func doesNotFire(enabled: Bool, remaining: Macros, hour: Int) {
        #expect(ReminderRule.fireDate(enabled: enabled, hour: 20, remaining: remaining, target: target,
                                      now: at(hour), calendar: utc) == nil)
    }

    @Test func noTargetsNoReminder() {
        #expect(ReminderRule.fireDate(enabled: true, hour: 20, remaining: nil, target: nil, now: at(14), calendar: utc) == nil)
    }

    @Test func smallTargetsStillNeedAMeaningfulGap() {
        // 20 % of a small fat target is 4 g; the 10 g minimum keeps a trace from counting.
        let small = Macros(kcal: 1200, protein: 60, carbs: 100, fat: 20)
        #expect(!ReminderRule.hasGap(remaining: Macros(kcal: 150, protein: 10, carbs: 12, fat: 6), target: small))
        #expect(ReminderRule.hasGap(remaining: Macros(kcal: 150, protein: 10, carbs: 12, fat: 10), target: small))
    }
}

@MainActor
@Suite("HealthSync")
struct HealthSyncTests {
    @Test func importsOnlyNewSamplesFromOtherSources() throws {
        let container = try Persistence.makeContainer(inMemory: true)
        let repo = NutritionRepository(context: container.mainContext)
        let samples = [
            HealthWeight(id: "a", date: .now, kg: 85, writtenByThisApp: false),
            HealthWeight(id: "b", date: .now, kg: 84.8, writtenByThisApp: true),
        ]
        #expect(HealthSync.importWeights(samples, into: repo) == 1)
        #expect(HealthSync.importWeights(samples, into: repo) == 0)
        #expect(repo.weights().first?.source == .health)
    }

    @Test func writesEachFinishedWorkoutOnce() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let workout = Workout(startedAt: start, title: "Full body A")
        #expect(HealthSync.workoutToSave(workout) == nil)                 // still in progress
        workout.endedAt = start.addingTimeInterval(30)
        #expect(HealthSync.workoutToSave(workout) == nil)                 // under a minute: started by mistake
        workout.endedAt = start.addingTimeInterval(3_000)
        let span = HealthSync.workoutToSave(workout)
        #expect(span?.start == start)
        #expect(span?.end == start.addingTimeInterval(3_000))
        workout.healthWorkoutId = "hk-1"
        #expect(HealthSync.workoutToSave(workout) == nil)                 // already in Health
    }
}
