import Testing
@testable import Lift

@Suite("EnergyEngine — SPEC §10.1")
struct EnergyEngineTests {
    let man = BodyProfile(sex: .male, ageYears: 30, heightCm: 180, weightKg: 85,
                          activity: .moderate, goal: .recomposition)
    let woman = BodyProfile(sex: .female, ageYears: 25, heightCm: 165, weightKg: 60,
                            activity: .sedentary, goal: .fatLoss)

    @Test func bmrUsesMifflinStJeor() {
        #expect(EnergyEngine.bmr(man) == 1830)          // 850 + 1125 − 150 + 5
        #expect(EnergyEngine.bmr(woman) == 1345.25)     // 600 + 1031.25 − 125 − 161
    }

    @Test(arguments: [
        (ActivityLevel.sedentary, 1.2), (.light, 1.375), (.moderate, 1.55),
        (.active, 1.725), (.veryActive, 1.9),
    ])
    func tdeeAppliesActivityFactor(level: ActivityLevel, factor: Double) {
        var p = man
        p.activity = level
        #expect(EnergyEngine.tdee(p) == 1830 * factor)
    }

    @Test func recompositionDefaults() {
        let t = EnergyEngine.targets(for: man)
        // TDEE 2836.5 × 0.90 = 2552.85 → 2550
        #expect(t.macros.kcal == 2550)
        #expect(t.macros.protein == 170)      // 2.0 g/kg
        #expect(t.macros.fat == 68)           // 0.8 g/kg
        #expect(t.macros.carbs == 315)        // (2550 − 680 − 612) / 4 = 314.5
        #expect(t.kcalReasons.contains(.goalAdjustment(goal: .recomposition, percent: -10)))
        #expect(t.carbsReasons == [.carbsRemainder])
        #expect(t.proteinReasons == [.proteinPerKg(gramsPerKg: 2.0)])
    }

    @Test func recompositionIsTenPercentBelowTDEE() {
        let t = EnergyEngine.targets(for: man)
        #expect(t.kcalReasons.contains(.goalAdjustment(goal: .recomposition, percent: -10)))
        #expect(t.weeklyChangeKg == -0.26)        // (2550 − 2836.5) × 7 / 7700
    }

    @Test func maintainUsesTDEE() {
        var p = man
        p.goal = .maintain
        let t = EnergyEngine.targets(for: p)
        #expect(t.macros.kcal == 2840)            // 2836.5 → 2840
        #expect(t.kcalReasons.contains(.maintain))
        #expect(t.weeklyChangeKg == 0)
    }

    @Test func fatLossFollowsPace() {
        var p = man
        p.goal = .fatLoss
        let t = EnergyEngine.targets(for: p, settings: TargetSettings(weeklyRateKg: 0.5))
        // 0.5 kg × 7700 / 7 = 550 kcal/day → 2286.5 → 2290
        #expect(t.macros.kcal == 2290)
        #expect(t.kcalReasons.contains(.lossPace(kgPerWeek: 0.5, kcalPerDay: 550)))
        #expect(t.weeklyChangeKg == -0.5)
        #expect(abs(t.plannedDailyDeficit - 546.5) < 0.01)
    }

    @Test func fatLossIsCappedByBodyWeightAndTDEEShare() {
        var p = man
        p.goal = .fatLoss
        let t = EnergyEngine.targets(for: p, settings: TargetSettings(weeklyRateKg: 1.0))
        // 1 % of 85 kg = 0.85 kg/week → 935 kcal; 25 % of TDEE = 709 kcal wins.
        #expect(t.kcalReasons.contains(.rateCapped(kgPerWeek: 0.85)))
        #expect(t.kcalReasons.contains(.deficitCapped(percent: 25)))
        #expect(t.kcalReasons.contains(.lossPace(kgPerWeek: 0.64, kcalPerDay: 709)))
        #expect(t.macros.kcal == 2130)            // 2836.5 − 709.1
    }

    @Test func muscleGainFollowsPaceAndIsCapped() {
        var p = man
        p.goal = .muscleGain
        let slow = EnergyEngine.targets(for: p, settings: TargetSettings(weeklyRateKg: 0.25))
        #expect(slow.macros.kcal == 3110)         // 2836.5 + 275
        #expect(slow.kcalReasons.contains(.gainPace(kgPerWeek: 0.25, kcalPerDay: 275)))
        let fast = EnergyEngine.targets(for: p, settings: TargetSettings(weeklyRateKg: 1.0))
        #expect(fast.kcalReasons.contains(.rateCapped(kgPerWeek: 0.5)))
        #expect(fast.macros.kcal == 3390)         // + 550
        #expect(fast.weeklyChangeKg == 0.5)
    }

    /// The owner's case (2026-11-17): calibration used to scale the target to ≈ 1,150 kcal with 22 g carbs.
    /// Now: measured burn 2,185 (10,000 steps a day), 0.4 kg a week, no scaling.
    @Test func ownerTargetsFromMeasuredBurn() {
        let owner = BodyProfile(sex: .male, ageYears: 36, heightCm: 170, weightKg: 70, activity: .light, goal: .fatLoss)
        let bmr = EnergyEngine.bmr(owner)
        #expect(bmr == 1587.5)                    // 700 + 1062.5 − 180 + 5
        let days = (0..<14).map { _ in DayActivity(steps: 10_000, activeEnergy: nil) }
        let measured = try! #require(EnergyEngine.measuredTDEE(days: days, bmr: bmr, weightKg: 70))
        #expect(measured.kcal == 2185)            // 1587.5 × 1.2 + 10,000 × 0.0004 × 70
        #expect(measured.days == 14)
        let t = EnergyEngine.targets(for: owner, settings: TargetSettings(weeklyRateKg: 0.4), measured: measured)
        #expect(t.tdee == 2185)
        #expect(t.kcalReasons.contains(.measuredTDEE(kcal: 2185, days: 14)))
        #expect(t.macros.kcal == 1750)            // 2185 − 440
        #expect(t.macros.protein == 140)
        #expect(t.macros.fat == 56)
        #expect(t.macros.carbs == 172)            // (1750 − 560 − 504) / 4 = 171.5
        #expect(t.weeklyChangeKg == -0.4)
        #expect(t.plannedDailyDeficit == 435)
    }

    @Test func measuredBurnNeedsSevenDaysWithHealthData() {
        let some = (0..<6).map { _ in DayActivity(steps: 8000, activeEnergy: nil) }
        let empty = (0..<8).map { _ in DayActivity(steps: nil, activeEnergy: nil) }
        #expect(EnergyEngine.measuredTDEE(days: some + empty, bmr: 1800, weightKg: 80) == nil)
        // Active energy wins over steps; days without data are left out of the average.
        let mixed = empty + (0..<7).map { i in DayActivity(steps: 9000, activeEnergy: i < 4 ? 500 : nil) }
        let m = try! #require(EnergyEngine.measuredTDEE(days: mixed, bmr: 1800, weightKg: 80))
        #expect(m.days == 7)
        // 4 × (1980 + 500) + 3 × (2160 + 288) = 9920 + 7344 → / 7 = 2466.3
        #expect(m.kcal == 2466)
        // Only the last 14 days count (oldest first, yesterday last).
        let old = (0..<20).map { _ in DayActivity(steps: 20_000, activeEnergy: nil) }
        #expect(EnergyEngine.measuredTDEE(days: old + empty + empty, bmr: 1800, weightKg: 80) == nil)
    }

    @Test func factorTDEEWhenNothingMeasured() {
        let t = EnergyEngine.targets(for: man)
        #expect(t.tdee == 1830 * 1.55)
        #expect(t.kcalReasons.contains(.tdee(kcal: 1830 * 1.55, activity: .moderate)))
    }

    @Test func bmrUsesLeanMassWhenBodyFatIsKnown() {
        var p = man
        p.weightKg = 70
        p.bodyFatPercent = 20
        #expect(abs(EnergyEngine.bmr(p) - 1579.6) < 0.001)   // 370 + 21.6 × 56
        #expect(EnergyEngine.targets(for: p).kcalReasons.first == .bmrLeanMass(kcal: 1579.6, leanKg: 56))
        for implausible in [0.0, 2, 70] {
            p.bodyFatPercent = implausible
            #expect(EnergyEngine.bmr(p) == 1680)             // Mifflin: 700 + 1125 − 150 + 5
        }
    }

    @Test func paceOffersFourHundredGrams() {
        #expect(NutritionGoal.fatLoss.paceOptions == [0.25, 0.4, 0.5, 0.75, 1.0])
    }

    @Test func caloriesNeverBelowBMR() {
        let t = EnergyEngine.targets(for: woman)
        // TDEE 1614.3 × 0.80 = 1291 < BMR 1345.25 → BMR, rounded to 1350
        #expect(t.macros.kcal == 1350)
        #expect(t.kcalReasons.contains(.bmrFloor(kcal: 1345.25)))
        #expect(t.macros.carbs == 110)        // (1350 − 480 − 432) / 4 = 109.5
    }

    @Test func proteinPerKgIsClampedToAllowedRange() {
        let high = EnergyEngine.targets(for: man, settings: TargetSettings(proteinPerKg: 3.0))
        #expect(high.macros.protein == 187)   // 2.2 × 85
        let low = EnergyEngine.targets(for: man, settings: TargetSettings(proteinPerKg: 1.0))
        #expect(low.macros.protein == 136)    // 1.6 × 85
    }

    @Test func fatPerKgHasAFloor() {
        let t = EnergyEngine.targets(for: man, settings: TargetSettings(fatPerKg: 0.3))
        #expect(t.macros.fat == 51)           // 0.6 × 85
    }

    @Test func fatDropsToFloorBeforeCarbsGoNegative() {
        let t = EnergyEngine.targets(for: man, overrides: TargetOverrides(kcal: 1000))
        #expect(t.macros.kcal == 1000)
        #expect(t.macros.fat == 51)
        #expect(t.macros.carbs == 0)
        #expect(t.fatReasons == [.fatReducedToFit(gramsPerKg: 0.6)])
        #expect(t.kcalReasons == [.overridden])
    }

    @Test func overriddenCarbsWithoutKcalDeriveCalories() {
        let t = EnergyEngine.targets(for: man, overrides: TargetOverrides(carbs: 200))
        #expect(t.macros.kcal == 2092)        // 680 + 800 + 612
        #expect(t.kcalReasons == [.kcalFromMacros])
        #expect(t.carbsReasons == [.overridden])
    }

    @Test func overriddenProteinAndFatKeepCarbsAsRemainder() {
        let t = EnergyEngine.targets(for: man, overrides: TargetOverrides(protein: 150, fat: 70))
        #expect(t.macros.protein == 150)
        #expect(t.macros.fat == 70)
        #expect(t.macros.carbs == 330)        // (2550 − 600 − 630) / 4
        #expect(t.proteinReasons == [.overridden])
        #expect(t.fatReasons == [.overridden])
    }

    @Test func overriddenFatIsNeverReduced() {
        let t = EnergyEngine.targets(for: man, overrides: TargetOverrides(kcal: 1000, fat: 80))
        #expect(t.macros.fat == 80)
        #expect(t.macros.carbs == 0)
    }

    @Test func exposesBmrAndTdee() {
        let t = EnergyEngine.targets(for: man)
        #expect(t.bmr == 1830)
        #expect(t.tdee == 2836.5)
    }
}
