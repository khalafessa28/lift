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

    @Test(arguments: [(NutritionGoal.fatLoss, -20), (.muscleGain, 10), (.recomposition, -10)])
    func goalAdjustmentPercent(goal: NutritionGoal, percent: Int) {
        var p = man
        p.goal = goal
        let t = EnergyEngine.targets(for: p)
        #expect(t.kcalReasons.contains(.goalAdjustment(goal: goal, percent: percent)))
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
