import Foundation
import SwiftData
import Testing
@testable import Lift

@Suite("ReminderRule — SPEC §12")
struct ReminderRuleTests {
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func at(_ hour: Int) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour))!
    }

    @Test func firesTodayAtTheHourWhenGapRemains() {
        #expect(ReminderRule.fireDate(enabled: true, hour: 20, proteinRemaining: 45, now: at(14), calendar: utc) == at(20))
    }

    @Test(arguments: [
        (false, 45.0, 14),   // disabled
        (true, 20.0, 14),    // gap not above 20 g
        (true, 45.0, 21),    // time already passed
    ])
    func doesNotFire(enabled: Bool, remaining: Double, hour: Int) {
        #expect(ReminderRule.fireDate(enabled: enabled, hour: 20, proteinRemaining: remaining, now: at(hour), calendar: utc) == nil)
    }

    @Test func noTargetsNoReminder() {
        #expect(ReminderRule.fireDate(enabled: true, hour: 20, proteinRemaining: nil, now: at(14), calendar: utc) == nil)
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
}
