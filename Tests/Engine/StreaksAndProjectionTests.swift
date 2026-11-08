import Foundation
import Testing
@testable import Lift

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func day(_ offset: Int, hour: Int = 9) -> Date {
    let base = utc.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour))!
    return utc.date(byAdding: .day, value: offset, to: base)!
}

@Suite("Streaks — SPEC §12")
struct StreaksTests {
    @Test func countsConsecutiveDaysEndingToday() {
        let days: Set<Date> = [day(0), day(-1), day(-2), day(-4)]
        #expect(Streaks.current(achievedDays: days, today: day(0, hour: 22), calendar: utc) == 3)
    }

    @Test func todayInProgressDoesNotBreakTheStreak() {
        let days: Set<Date> = [day(-1), day(-2)]
        #expect(Streaks.current(achievedDays: days, today: day(0), calendar: utc) == 2)
    }

    @Test func gapYesterdayResetsToZero() {
        let days: Set<Date> = [day(-2), day(-3)]
        #expect(Streaks.current(achievedDays: days, today: day(0), calendar: utc) == 0)
    }

    @Test func timeOfDayIsIgnored() {
        let days: Set<Date> = [day(0, hour: 23), day(-1, hour: 0)]
        #expect(Streaks.current(achievedDays: days, today: day(0, hour: 1), calendar: utc) == 2)
    }

    @Test func dayAchievementRules() {
        let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)
        #expect(DayAchievement.proteinReached(eaten: Macros(protein: 153), target: target))
        #expect(!DayAchievement.proteinReached(eaten: Macros(protein: 152), target: target))
        #expect(DayAchievement.logged(eaten: Macros(kcal: 1250), target: target))
        #expect(!DayAchievement.logged(eaten: Macros(kcal: 1249), target: target))
        #expect(DayAchievement.stepsReached(steps: 8000, goal: 8000))
        #expect(!DayAchievement.stepsReached(steps: 7999, goal: 8000))
    }
}

@Suite("Projection — SPEC §13")
struct ProjectionTests {
    @Test func expectedWeeklyChangeIsARange() {
        // Intake 2500, TDEE 2800: balance −300/day.
        let r = Projection.expectedWeeklyChange(averageIntakeKcal: 2500, tdee: 2800)
        #expect(abs(r.lowerBound - (2500 - 3080) * 7 / 7700) < 1e-9)   // TDEE +10 %
        #expect(abs(r.upperBound - (2500 - 2520) * 7 / 7700) < 1e-9)   // TDEE −10 %
        #expect(r.lowerBound < -0.27 && r.upperBound > -0.27)          // point estimate inside
    }

    @Test func recentAverageUsesLastSevenDaysOrLatest() {
        let w = [WeighIn(date: day(0), kg: 84), WeighIn(date: day(-3), kg: 86), WeighIn(date: day(-10), kg: 90)]
        #expect(WeightTrend.recentAverage(w, asOf: day(0), calendar: utc) == 85)
        let old = [WeighIn(date: day(-10), kg: 90), WeighIn(date: day(-20), kg: 91)]
        #expect(WeightTrend.recentAverage(old, asOf: day(0), calendar: utc) == 90)
        #expect(WeightTrend.recentAverage([], asOf: day(0), calendar: utc) == nil)
    }

    @Test func weeklySlopeFromLeastSquares() {
        // −0.1 kg per day for 21 days → −0.7 kg/week.
        let w = (0...21).map { WeighIn(date: day(-$0), kg: 85 + 0.1 * Double($0)) }
        let slope = WeightTrend.weeklySlope(w, asOf: day(0), calendar: utc)!
        #expect(abs(slope - -0.7) < 1e-6)
    }

    @Test func weeklySlopeNeedsEnoughData() {
        let few = [WeighIn(date: day(0), kg: 85), WeighIn(date: day(-7), kg: 86), WeighIn(date: day(-14), kg: 87)]
        #expect(WeightTrend.weeklySlope(few, asOf: day(0), calendar: utc) == nil)        // < 4 weigh-ins
        let short = (0..<6).map { WeighIn(date: day(-$0), kg: 85) }
        #expect(WeightTrend.weeklySlope(short, asOf: day(0), calendar: utc) == nil)      // < 14 days span
    }

    @Test func weeklySlopeIgnoresWeighInsOutsideWindow() {
        var w = (0...14).map { WeighIn(date: day(-$0), kg: 85) }
        w.append(WeighIn(date: day(-60), kg: 120))
        #expect(WeightTrend.weeklySlope(w, asOf: day(0), calendar: utc) == 0)
    }
}
