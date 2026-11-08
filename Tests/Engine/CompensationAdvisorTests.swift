import Testing
@testable import Lift

@Suite("CompensationAdvisor — SPEC §11.4")
struct CompensationAdvisorTests {
    let target = Macros(kcal: 2500, protein: 170, carbs: 300, fat: 70)

    func input(kcal: Double, fat: Double, mealsLeft: Int = 0, steps: Int? = 3000, weight: Double = 85) -> CompensationInput {
        CompensationInput(eaten: Macros(kcal: kcal, protein: 150, carbs: 250, fat: fat), target: target,
                          bmr: 1830, weightKg: weight, stepsToday: steps, stepGoal: 8000, mealsLeft: mealsLeft)
    }

    @Test func nothingToDoWhenOnTarget() {
        let p = CompensationAdvisor.plan(input(kcal: 2400, fat: 65))
        #expect(p.actions.isEmpty)
        #expect(p.notes.isEmpty)
    }

    @Test func fatOverWithMealsLeftKeepsTheRestLean() {
        // Fat already 80 g (target 70) at 1500 kcal, two meals to go.
        let p = CompensationAdvisor.plan(input(kcal: 1500, fat: 80, mealsLeft: 2))
        #expect(p.actions == [.keepRestLean(kcalLeft: 1000, mealsLeft: 2)])
        #expect(p.notes == [.fatOverButCaloriesWithinTarget])
    }

    @Test func smallFatExcessIsIgnored() {
        let p = CompensationAdvisor.plan(input(kcal: 1500, fat: 75, mealsLeft: 2))
        #expect(p.actions.isEmpty)
    }

    @Test func surplusUnderHundredGetsNoActivityAdvice() {
        let p = CompensationAdvisor.plan(input(kcal: 2599, fat: 70))
        #expect(p.actions.isEmpty)
    }

    @Test func surplusSuggestsStepsOrCardio() {
        // 300 kcal over; 85 kg → 0.034 kcal/step → 8823.5 steps → capped at 6000 (204 kcal).
        // Bike: (6.8 − 1) × 3.5 × 85 / 200 = 8.6275 kcal/min → 34.8 → 35 min (≈ 302 kcal) covers it.
        let p = CompensationAdvisor.plan(input(kcal: 2800, fat: 90))
        #expect(p.surplusKcal == 300)
        guard case let .extraSteps(steps, total, stepKcal) = p.actions[0] else {
            Issue.record("expected steps first"); return
        }
        #expect(steps == 6000)
        #expect(total == 14000)
        #expect(abs(stepKcal - 204) < 0.01)
        guard case let .cardio(kind, minutes, _) = p.actions[1] else {
            Issue.record("expected cardio second"); return
        }
        #expect(kind == .stationaryBike)
        #expect(minutes == 35)
        #expect(p.actions.count == 2)          // cardio covers it, nothing to spread
        #expect(p.uncoveredKcal == 0)
        #expect(p.notes.contains(.surplusMostlyFromFat(fatKcal: 180)))
    }

    @Test func stepsRoundUpToFiveHundred() {
        // 120 kcal / (0.0004 × 85) = 3529 → 4000 steps
        let p = CompensationAdvisor.plan(input(kcal: 2620, fat: 70))
        #expect(p.actions.first == .extraSteps(steps: 4000, totalStepTarget: 12000, kcal: 136))
    }

    @Test func lightPersonGetsMoreStepsForSameSurplus() {
        let heavy = CompensationAdvisor.plan(input(kcal: 2620, fat: 70, weight: 100))
        let light = CompensationAdvisor.plan(input(kcal: 2620, fat: 70, weight: 60))
        guard case let .extraSteps(h, _, _) = heavy.actions[0], case let .extraSteps(l, _, _) = light.actions[0] else {
            Issue.record("expected steps"); return
        }
        #expect(l > h)
    }

    @Test func bigSurplusIsSpreadOverComingDaysAboveBmr() {
        // 1000 kcal over. Bike 45 min ≈ 388 kcal; 612 left → 150/day max (target − BMR = 670) → 5 days.
        let p = CompensationAdvisor.plan(input(kcal: 3500, fat: 120))
        guard case let .cardio(_, minutes, cardioKcal) = p.actions[1] else {
            Issue.record("expected cardio"); return
        }
        #expect(minutes == 45)
        guard case let .spreadOverDays(perDay, days) = p.actions[2] else {
            Issue.record("expected spread"); return
        }
        #expect(days == 5)
        #expect(perDay <= 150)
        #expect(abs(perDay * Double(days) - (1000 - cardioKcal)) < 1)
        #expect(p.uncoveredKcal == 0)
    }

    @Test func spreadNeverGoesBelowBmrAndCapsAtSevenDays() {
        // Target only 50 kcal above BMR → at most 50/day for 7 days.
        let tight = CompensationInput(eaten: Macros(kcal: 3880, protein: 150, carbs: 400, fat: 120),
                                      target: Macros(kcal: 1880, protein: 170, carbs: 150, fat: 70),
                                      bmr: 1830, weightKg: 85, stepsToday: 0, stepGoal: 8000, mealsLeft: 0)
        let p = CompensationAdvisor.plan(tight)
        guard case let .spreadOverDays(perDay, days) = p.actions.last else {
            Issue.record("expected spread"); return
        }
        #expect(perDay == 50)
        #expect(days == 7)
        #expect(p.uncoveredKcal > 0)
    }

    @Test func noSpreadWhenTargetIsAlreadyAtBmr() {
        let atBmr = CompensationInput(eaten: Macros(kcal: 3830, protein: 150, carbs: 400, fat: 120),
                                      target: Macros(kcal: 1830, protein: 170, carbs: 150, fat: 70),
                                      bmr: 1830, weightKg: 85, stepsToday: 0, stepGoal: 8000, mealsLeft: 0)
        let p = CompensationAdvisor.plan(atBmr)
        #expect(!p.actions.contains { if case .spreadOverDays = $0 { true } else { false } })
        #expect(p.uncoveredKcal > 0)
    }

    @Test func fatOverAndSurplusWithMealsLeftGivesBoth() {
        let p = CompensationAdvisor.plan(input(kcal: 2700, fat: 95, mealsLeft: 1))
        #expect(p.actions.first == .keepRestLean(kcalLeft: 0, mealsLeft: 1))
        #expect(p.actions.count == 3)          // lean + steps + cardio
        #expect(!p.notes.contains(.fatOverButCaloriesWithinTarget))
    }
}
