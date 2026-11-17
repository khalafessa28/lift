import Foundation
import SwiftData
import Testing
@testable import Lift

@MainActor
@Suite("Training repository and transfer")
struct TrainingRepositoryTests {
    let container: ModelContainer
    let training: TrainingRepository
    let calendar: Calendar

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        calendar = c
        training = TrainingRepository(context: container.mainContext, calendar: c)
    }

    func at(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    let draft = PlanDraft(name: "Full body", source: .template, rationale: "3 days", days: [
        .init(weekday: 1, kind: .gym, title: "A", focusMuscles: ["chest", "quadriceps"], items: [
            .init(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
            .init(exerciseId: "Dumbbell_Bench_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 90),
        ]),
        .init(weekday: 3, kind: .class, title: "Spinning", classId: "spinning"),
        .init(weekday: 4, kind: .rest),
    ])

    @Test func savingADraftRoundTripsAndKeepsOneActivePlan() {
        let first = training.save(draft)
        #expect(training.draft(of: first) == draft)
        #expect(training.activePlan() === first)

        var other = draft
        other.name = "Upper/lower"
        let second = training.save(other, createdAt: at(day: 10, hour: 9))
        #expect(training.activePlan() === second)
        #expect(training.plans().filter(\.isActive).count == 1)
    }

    @Test func planDaysFollowTheWeekday() {
        training.save(draft)
        // 2026-11-15 is a Sunday (weekday 1).
        #expect(training.planDays(on: at(day: 15, hour: 8)).map(\.title) == ["A"])
        #expect(training.planDays(on: at(day: 16, hour: 8)).isEmpty)
    }

    @Test func secondCheckInForTheSameDayReplacesTheFirstAndClamps() {
        let plan = training.save(draft)
        let day = plan.sortedDays[0]
        training.checkIn(.init(date: at(day: 15, hour: 18), planDayId: day.dayId, kind: .gym, title: "A",
                               status: .partial, effort: 12, soreness: -1))
        training.checkIn(.init(date: at(day: 15, hour: 20), planDayId: day.dayId, kind: .gym, title: "A",
                               status: .done, effort: 7, soreness: 2))
        let rows = training.checkIns(on: at(day: 15, hour: 0))
        #expect(rows.count == 1)
        #expect(rows[0].status == .done)
        #expect(rows[0].effort == 7)

        training.checkIn(.init(date: at(day: 16, hour: 18), planDayId: nil, kind: .cardio, title: "Walk",
                               status: .done, effort: 12, soreness: 9))
        let walk = training.checkIns(on: at(day: 16, hour: 0))[0]
        #expect(walk.effort == 10)
        #expect(walk.soreness == 3)
    }

    @Test func exportImportCarriesTrainingAndDeduplicates() throws {
        let profile = training.profile()
        profile.daysPerWeek = 4
        profile.modality = .mixed
        profile.preferredWeekdays = [5, 1, 3, 3]
        training.save(draft, createdAt: at(day: 10, hour: 9))
        training.checkIn(.init(date: at(day: 15, hour: 18), planDayId: nil, kind: .gym, title: "A", status: .done,
                               effort: 7))
        let nutrition = NutritionRepository(context: container.mainContext, calendar: calendar)
        let data = try DataTransfer.export(nutrition, now: at(day: 16, hour: 22))

        let other = try Persistence.makeContainer(inMemory: true)
        let target = NutritionRepository(context: other.mainContext, calendar: calendar)
        let first = try DataTransfer.importData(data, into: target, applyProfile: true)
        #expect(first.plans == 1)
        #expect(first.checkIns == 1)
        let imported = TrainingRepository(context: other.mainContext, calendar: calendar)
        #expect(imported.profile().daysPerWeek == 4)
        #expect(imported.profile().modality == .mixed)
        #expect(imported.profile().preferredWeekdays == [1, 3, 5])
        #expect(imported.activePlan().map(imported.draft(of:)) == draft)

        let again = try DataTransfer.importData(data, into: target)
        #expect(again.plans == 0)
        #expect(again.checkIns == 0)
    }

    @Test func versionOneFilesStillImport() throws {
        let nutrition = NutritionRepository(context: container.mainContext, calendar: calendar)
        let json = #"{"version":1,"entries":[]}"#
        let summary = try DataTransfer.importData(Data(json.utf8), into: nutrition)
        #expect(summary.plans == 0)
    }
}
