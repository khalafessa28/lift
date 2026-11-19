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

    /// A balanced day: calories, protein, carbs and fat all within ±10 % of their targets — none counts more.
    @Test(arguments: [
        (Macros(kcal: 2400, protein: 160, carbs: 290, fat: 72), true),
        (Macros(kcal: 2250, protein: 153, carbs: 270, fat: 63), true),    // every value at −10 %
        (Macros(kcal: 2750, protein: 187, carbs: 330, fat: 77), true),    // every value at +10 %
        (Macros(kcal: 2400, protein: 152, carbs: 290, fat: 72), false),   // protein short
        (Macros(kcal: 2400, protein: 160, carbs: 260, fat: 72), false),   // carbs short
        (Macros(kcal: 2400, protein: 160, carbs: 290, fat: 78), false),   // fat over
        (Macros(kcal: 2760, protein: 160, carbs: 290, fat: 72), false),   // calories over
        (Macros(kcal: 2240, protein: 160, carbs: 290, fat: 72), false),   // calories short
    ])
    func balancedDay(eaten: Macros, expected: Bool) {
        let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)
        #expect(DayAchievement.balanced(eaten: eaten, target: target) == expected)
    }

    @Test func dayAchievementRules() {
        let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)
        #expect(!DayAchievement.balanced(eaten: .zero, target: .zero))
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

    @Test func waistTrendUsesALongerWindowAndFewerPoints() {
        // −0.5 cm a week, measured every 7 days for 3 weeks.
        let m = (0...3).map { (date: day(-$0 * 7), cm: 94 + 0.5 * Double($0)) }
        let slope = WaistTrend.weeklySlope(m, asOf: day(0), calendar: utc)!
        #expect(abs(slope - -0.5) < 1e-6)
        // Two measurements are not a trend; three within 10 days are too short.
        #expect(WaistTrend.weeklySlope(Array(m.prefix(2)), asOf: day(0), calendar: utc) == nil)
        let short = (0..<3).map { (date: day(-$0 * 5), cm: 94.0) }
        #expect(WaistTrend.weeklySlope(short, asOf: day(0), calendar: utc) == nil)
        // Older than 56 days is ignored.
        let old = m + [(date: day(-70), cm: 110)]
        #expect(abs(WaistTrend.weeklySlope(old, asOf: day(0), calendar: utc)! - -0.5) < 1e-6)
    }
}
