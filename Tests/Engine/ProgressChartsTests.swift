import Foundation
import Testing
@testable import Lift

@Suite("Progress charts — SPEC phase 2 #4–5")
struct ProgressChartsTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 1
        return c
    }()

    func day(_ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))!
    }

    @Test func heatmapIsWeeksOfSevenEndingThisWeek() {
        // 2026-11-18 is a Wednesday; weeks start on Sunday.
        let grid = ProgressCharts.activity(levels: [calendar.startOfDay(for: day(16)): .logged], endingOn: day(18),
                                           weeks: 3, calendar: calendar)
        #expect(grid.count == 3)
        #expect(grid.allSatisfy { $0.count == 7 })
        #expect(grid[0][0].date == calendar.startOfDay(for: day(1)))
        let last = grid[2]
        #expect(last[0].date == calendar.startOfDay(for: day(15)))
        #expect(last[1].level == .logged)
        #expect(last[3].isFuture == false)
        #expect(last[4].isFuture && last[4].level == .none)
    }

    @Test func levelsTakeTheHighestAndSkipMissed() {
        let checkIns = [
            CheckInRecord(date: day(10, hour: 18), planDayId: nil, kind: .class, title: "Spin", status: .done),
            CheckInRecord(date: day(11, hour: 18), planDayId: nil, kind: .gym, title: "A", status: .missed),
            CheckInRecord(date: day(12, hour: 18), planDayId: nil, kind: .gym, title: "A", status: .partial),
        ]
        let levels = ProgressCharts.levels(checkIns: checkIns, workouts: [day(12, hour: 17)], calendar: calendar)
        #expect(levels[calendar.startOfDay(for: day(10))] == .checkedIn)
        #expect(levels[calendar.startOfDay(for: day(11))] == nil)
        #expect(levels[calendar.startOfDay(for: day(12))] == .logged)
    }

    @Test func weeklySetsCountHardSetsAndKeepEmptyWeeks() {
        func workout(_ d: Int, sets: Int) -> LoggedWorkout {
            LoggedWorkout(startedAt: day(d), entries: [LoggedEntry(
                exerciseId: "x", plannedSets: sets, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 90,
                sets: [LoggedSet(kind: .warmup, weight: 20, reps: 8, done: true)]
                    + Array(repeating: LoggedSet(kind: .working, weight: 50, reps: 8, done: true), count: sets))])
        }
        let weeks = ProgressCharts.weeklySets([workout(2, sets: 6), workout(4, sets: 4), workout(16, sets: 9)],
                                              weeks: 3, endingOn: day(18), calendar: calendar)
        #expect(weeks.map(\.sets) == [10, 0, 9])
        #expect(weeks[0].weekStart == calendar.startOfDay(for: day(1)))
    }

    @Test func goalPathStopsAtTheTargetOrToday() {
        let start = day(1)
        // 70 → 65 kg at 0.5 kg a week: 10 weeks, so by day 15 (2 weeks) it is at 69.
        let soon = ProgressCharts.goalPath(start: start, startKg: 70, targetKg: 65, weeklyRateKg: 0.5, until: day(15))
        #expect(soon.count == 2)
        #expect(abs(soon[1].kg - 69) < 1e-9)
        // Far in the future: ends at the target.
        let far = ProgressCharts.goalPath(start: start, startKg: 70, targetKg: 65, weeklyRateKg: 0.5,
                                          until: start.addingTimeInterval(86_400 * 365))
        #expect(far[1].kg == 65)
        #expect(ProgressCharts.goalPath(start: start, startKg: 70, targetKg: 65, weeklyRateKg: 0, until: day(15)).isEmpty)
    }
}
