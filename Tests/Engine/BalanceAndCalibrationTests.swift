import Foundation
import Testing
@testable import Lift

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 7   // Saturday
    return c
}()

/// 2026-11-09 (Monday) at `hour`, shifted by `offset` days.
private func day(_ offset: Int, hour: Int = 12) -> Date {
    utc.date(byAdding: .day, value: offset, to: utc.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: hour))!)!
}

@Suite("Calibration — SPEC §15.3")
struct CalibrationTests {
    func records(_ kcal: Double, days: Int) -> [DayRecord] {
        (0..<days).map { DayRecord(date: day(-$0 - 1), eaten: Macros(kcal: kcal)) }
    }

    @Test func learnsLoggingGapFromWeightTrend() throws {
        // Logged 1,500 kcal; weight falls 0.5 kg/week → real burn ≈ 1,500 + 550 = 2,050.
        let weighIns = (0...21).filter { $0 % 3 == 0 }.map { WeighIn(date: day(-$0, hour: 7), kg: 85 + 0.5 / 7 * Double($0)) }
        let status = Calibration.status(completeDays: records(1500, days: 20), weighIns: weighIns,
                                        formulaTDEE: 2500, asOf: day(0), calendar: utc)
        guard case let .calibrated(r) = status else { Issue.record("expected calibrated"); return }
        #expect(abs(r.adaptiveTDEE - 2050) <= 1)
        #expect(r.factor == 0.82)                 // 2050 / 2500
        #expect(r.completeDays == 20)
    }

    @Test func factorIsClamped() {
        let flat = (0...21).filter { $0 % 3 == 0 }.map { WeighIn(date: day(-$0, hour: 7), kg: 85) }
        let low = Calibration.status(completeDays: records(800, days: 15), weighIns: flat,
                                     formulaTDEE: 2500, asOf: day(0), calendar: utc)
        #expect(low.factor == 0.6)
        let high = Calibration.status(completeDays: records(4000, days: 15), weighIns: flat,
                                      formulaTDEE: 2500, asOf: day(0), calendar: utc)
        #expect(high.factor == 1.25)
    }

    @Test func needsEnoughWeighInsAndDays() {
        let two = [WeighIn(date: day(0), kg: 85), WeighIn(date: day(-14), kg: 86)]
        #expect(Calibration.status(completeDays: records(1500, days: 20), weighIns: two,
                                   formulaTDEE: 2500, asOf: day(0), calendar: utc)
                == .needsData(weighInsNeeded: 2, completeDaysNeeded: 0))
        let enough = (0...21).filter { $0 % 3 == 0 }.map { WeighIn(date: day(-$0, hour: 7), kg: 85) }
        #expect(Calibration.status(completeDays: records(1500, days: 6), weighIns: enough,
                                   formulaTDEE: 2500, asOf: day(0), calendar: utc)
                == .needsData(weighInsNeeded: 0, completeDaysNeeded: 4))
    }
}

@Suite("EnergyBalance — SPEC §15.2")
struct EnergyBalanceTests {
    @Test func burnUsesStepsWhenAvailable() {
        // BMR 1830 × 1.2 + 9,000 × 0.0004 × 85 = 2196 + 306
        #expect(abs(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: 9000) - 2502) < 0.001)
        #expect(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: nil) == 2500)
        #expect(EnergyBalance.burn(bmr: 1830, tdee: 2500, weightKg: 85, steps: nil, calibration: 0.8) == 2000)
    }

    @Test func weekCountsCompleteDaysAgainstPlan() {
        // Week starts Saturday Nov 7. Today Monday Nov 9; Sat and Sun complete.
        let days = [BalanceDay(date: day(-2), intake: 1900, burn: 2500),
                    BalanceDay(date: day(-1), intake: 2200, burn: 2500),
                    BalanceDay(date: day(-9), intake: 1000, burn: 2500)]   // previous week, ignored
        let w = EnergyBalance.week(days: days, plannedDailyDeficit: 550, today: day(0), calendar: utc)
        #expect(w.planned == 3850)
        #expect(w.actual == 900)
        #expect(w.countedDays == 2)
        #expect(w.remainingDays == 5)            // Mon (today) … Fri
        #expect(w.perDayToStayOnPlan == 590)     // (3850 − 900) / 5
        #expect(abs(w.progress - 900.0 / 3850) < 1e-9)
    }

    @Test func todayCountsOnceComplete() {
        let days = [BalanceDay(date: day(0), intake: 2000, burn: 2500)]
        let w = EnergyBalance.week(days: days, plannedDailyDeficit: 500, today: day(0), calendar: utc)
        #expect(w.countedDays == 1)
        #expect(w.remainingDays == 4)            // Tue … Fri
    }

    @Test func cumulativeConvertsToRealKilograms() {
        let days = (0..<14).map { BalanceDay(date: day(-$0), intake: 1950, burn: 2500) }   // 550/day
        let all = EnergyBalance.cumulative(days: days, since: day(-13, hour: 0))
        #expect(all.delta == 7700)
        #expect(all.expectedKgChange == -1)
        let calibrated = EnergyBalance.cumulative(days: days, since: day(-13, hour: 0), calibration: 0.8)
        #expect(calibrated.expectedKgChange == -1.25)   // logged units ÷ 0.8 = real
        let recent = EnergyBalance.cumulative(days: days, since: day(-1, hour: 0))
        #expect(recent.countedDays == 2)
    }
}

@Suite("GoalPlan, meal pattern, completeness")
struct GoalAndPatternTests {
    @Test func weeksAndDateToTarget() {
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 85, weeklyChangeKg: -0.5) == 10)
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 95, weeklyChangeKg: -0.5) == nil)   // wrong way
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 85, weeklyChangeKg: 0) == nil)
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: nil, weeklyChangeKg: -0.5) == nil)
        #expect(GoalPlan.targetDate(currentKg: 90, targetKg: 85, weeklyChangeKg: -0.5, from: day(0), calendar: utc)
                == day(70))
    }

    @Test func twoMealPatternMorningAndMaghrib() {
        let p = MealPattern.twoMeals                 // morning 10:00, maghrib 18:00
        #expect(p.mainSlots == [.breakfast, .dinner])
        #expect(MealClock.mealsLeft(loggedSlots: [], now: day(0, hour: 8), pattern: p, calendar: utc) == [.breakfast, .dinner])
        #expect(MealClock.mealsLeft(loggedSlots: [.breakfast], now: day(0, hour: 11), pattern: p, calendar: utc) == [.dinner])
        // Morning meal skipped and its window passed: only maghrib left.
        #expect(MealClock.mealsLeft(loggedSlots: [], now: day(0, hour: 16), pattern: p, calendar: utc) == [.dinner])
        // Two meals already logged (in any main slots): nothing left, snack time.
        #expect(MealClock.currentSlot(loggedSlots: [.breakfast, .lunch], now: day(0, hour: 19), pattern: p, calendar: utc) == .snack)
    }

    @Test func implausibleWeightsAreRejected() {
        #expect(WeightUnit.isPlausible(kg: 86))
        #expect(!WeightUnit.isPlausible(kg: 8686))     // a doubled entry
        #expect(!WeightUnit.isPlausible(kg: 8.6))
        #expect(!WeightUnit.isPlausible(kg: nil))
    }

    @Test func completenessFollowsThePattern() {
        let two = MealPattern.twoMeals
        #expect(DayCompleteness.isComplete(loggedSlots: [.breakfast, .dinner, .snack], pattern: two, hasDayTotal: false, override: nil))
        #expect(!DayCompleteness.isComplete(loggedSlots: [.breakfast, .snack], pattern: two, hasDayTotal: false, override: nil))
        #expect(DayCompleteness.isComplete(loggedSlots: [], pattern: two, hasDayTotal: true, override: nil))
        #expect(!DayCompleteness.isComplete(loggedSlots: [.breakfast, .dinner], pattern: two, hasDayTotal: false, override: false))
        #expect(DayCompleteness.isComplete(loggedSlots: [.breakfast], pattern: two, hasDayTotal: false, override: true))
        #expect(!DayCompleteness.isComplete(loggedSlots: [.breakfast, .dinner], pattern: .threeMeals, hasDayTotal: false, override: nil))
    }
}
