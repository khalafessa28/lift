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

    /// Phase 2 #10: the adaptive TDEE is shown as a number only once 14 complete days back it.
    @Test func adaptiveTDEEShownFromFourteenCompleteDays() {
        let weighIns = (0...21).filter { $0 % 3 == 0 }.map { WeighIn(date: day(-$0, hour: 7), kg: 85) }
        let twelve = Calibration.status(completeDays: records(2400, days: 12), weighIns: weighIns,
                                        formulaTDEE: 2500, asOf: day(0), calendar: utc)
        guard case let .calibrated(early) = twelve else { Issue.record("expected calibrated"); return }
        #expect(!early.showsAdaptiveTDEE)
        let fourteen = Calibration.status(completeDays: records(2400, days: 14), weighIns: weighIns,
                                          formulaTDEE: 2500, asOf: day(0), calendar: utc)
        guard case let .calibrated(ready) = fourteen else { Issue.record("expected calibrated"); return }
        #expect(ready.showsAdaptiveTDEE)
        #expect(ready.adaptiveTDEE == 2400)      // flat weight: maintenance = what was logged
    }

    /// The factor only checks the logging (SPEC §15.3): it never scales a target.
    @Test(arguments: [(0.7, LoggingCheck.under(percent: 70)), (0.89, .under(percent: 89)), (0.9, .matches),
                      (1.1, .matches), (1.2, .over(percent: 120))])
    func loggingCheck(factor: Double, check: LoggingCheck) {
        let r = CalibrationResult(factor: factor, adaptiveTDEE: 2000, formulaTDEE: 2200, completeDays: 12, weighIns: 5)
        #expect(r.loggingCheck == check)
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
        let recent = EnergyBalance.cumulative(days: days, since: day(-1, hour: 0))
        #expect(recent.countedDays == 2)
    }
}

@Suite("GoalPlan, completeness, weekly history")
struct GoalAndCompletenessTests {
    @Test func weeksAndDateToTarget() {
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 85, weeklyChangeKg: -0.5) == 10)
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 95, weeklyChangeKg: -0.5) == nil)   // wrong way
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: 85, weeklyChangeKg: 0) == nil)
        #expect(GoalPlan.weeksToTarget(currentKg: 90, targetKg: nil, weeklyChangeKg: -0.5) == nil)
        #expect(GoalPlan.targetDate(currentKg: 90, targetKg: 85, weeklyChangeKg: -0.5, from: day(0), calendar: utc)
                == day(70))
    }

    @Test func implausibleWeightsAreRejected() {
        #expect(WeightUnit.isPlausible(kg: 86))
        #expect(!WeightUnit.isPlausible(kg: 8686))     // a doubled entry
        #expect(!WeightUnit.isPlausible(kg: 8.6))
        #expect(!WeightUnit.isPlausible(kg: nil))
    }

    @Test func aDayCountsOnceHalfTheTargetIsLogged() {
        #expect(DayCompleteness.isComplete(intakeKcal: 1000, targetKcal: 2000, hasDayTotal: false, override: nil))
        #expect(!DayCompleteness.isComplete(intakeKcal: 999, targetKcal: 2000, hasDayTotal: false, override: nil))
        #expect(!DayCompleteness.isComplete(intakeKcal: 120, targetKcal: 2000, hasDayTotal: false, override: nil))  // a tea
        #expect(DayCompleteness.isComplete(intakeKcal: 0, targetKcal: 2000, hasDayTotal: true, override: nil))
        #expect(DayCompleteness.isComplete(intakeKcal: 600, targetKcal: 2000, hasDayTotal: false, override: true))
        #expect(!DayCompleteness.isComplete(intakeKcal: 1900, targetKcal: 2000, hasDayTotal: false, override: false))
    }

    @Test func weeklyHistoryAndAdherence() {
        // This week (from Sat Nov 7): 2 days at 550 deficit. Last week (Oct 31–Nov 6): 3 days at 275.
        let days = [BalanceDay(date: day(-2), intake: 1950, burn: 2500), BalanceDay(date: day(-1), intake: 1950, burn: 2500),
                    BalanceDay(date: day(-3), intake: 2225, burn: 2500), BalanceDay(date: day(-4), intake: 2225, burn: 2500),
                    BalanceDay(date: day(-5), intake: 2225, burn: 2500)]
        let weeks = EnergyBalance.weeks(days: days, plannedDailyDeficit: 550, count: 3, today: day(0), calendar: utc)
        #expect(weeks.count == 3)
        #expect(weeks.map(\.countedDays) == [0, 3, 2])
        #expect(EnergyBalance.adherence(weeks[2], plannedDailyDeficit: 550) == 1)
        #expect(EnergyBalance.adherence(weeks[1], plannedDailyDeficit: 550) == 0.5)
        #expect(EnergyBalance.adherence(weeks[0], plannedDailyDeficit: 550) == nil)
        #expect(EnergyBalance.adherence(weeks[2], plannedDailyDeficit: 0) == nil)   // maintenance
    }

    @Test func verdictJudgesTheAverageNotSingleDays() {
        // Fat loss, 550 planned a day.
        #expect(Adherence.verdict(averageDaily: 520, plannedDailyDeficit: 550, countedDays: 5) == .onPlan)
        #expect(Adherence.verdict(averageDaily: 330, plannedDailyDeficit: 550, countedDays: 5) == .close)   // 60%
        #expect(Adherence.verdict(averageDaily: 100, plannedDailyDeficit: 550, countedDays: 5) == .offPlan)
        #expect(Adherence.verdict(averageDaily: -200, plannedDailyDeficit: 550, countedDays: 5) == .offPlan) // a surplus
        #expect(Adherence.verdict(averageDaily: 900, plannedDailyDeficit: 550, countedDays: 5) == .beyondPlan)
        #expect(Adherence.verdict(averageDaily: 520, plannedDailyDeficit: 550, countedDays: 2) == .notEnoughDays)
        // Gain: a planned surplus is a negative deficit.
        #expect(Adherence.verdict(averageDaily: -280, plannedDailyDeficit: -300, countedDays: 4) == .onPlan)
        #expect(Adherence.verdict(averageDaily: 100, plannedDailyDeficit: -300, countedDays: 4) == .offPlan)
        // Maintenance: close to zero is on plan.
        #expect(Adherence.verdict(averageDaily: -120, plannedDailyDeficit: 0, countedDays: 4) == .onPlan)
        #expect(Adherence.verdict(averageDaily: 250, plannedDailyDeficit: 0, countedDays: 4) == .close)
        #expect(Adherence.verdict(averageDaily: 500, plannedDailyDeficit: 0, countedDays: 4) == .offPlan)
    }

    @Test func monthAverageComesFromCountedDays() {
        // 30 days, 20 of them logged completely at 500 a day.
        let days = (0..<20).map { BalanceDay(date: day(-$0 - 1), intake: 2000, burn: 2500) }
        let month = EnergyBalance.cumulative(days: days, since: day(-29, hour: 0))
        #expect(month.countedDays == 20)
        #expect(month.averageDaily == 500)
        #expect(Adherence.verdict(averageDaily: month.averageDaily, plannedDailyDeficit: 550,
                                  countedDays: month.countedDays, minimumDays: Adherence.minimumMonthDays) == .onPlan)
        let empty = EnergyBalance.cumulative(days: [], since: day(-29, hour: 0))
        #expect(empty.averageDaily == nil)
    }
}
