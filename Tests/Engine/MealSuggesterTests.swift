import Testing
@testable import Lift

@Suite("MealSuggester — SPEC §11.3")
struct MealSuggesterTests {
    // Per serving.
    let chicken = FoodCandidate(id: "chicken", macros: Macros(kcal: 248, protein: 46, carbs: 0, fat: 5), scalable: true)
    let yogurt = FoodCandidate(id: "greek-yogurt", macros: Macros(kcal: 146, protein: 20, carbs: 8, fat: 4), scalable: true)
    let burger = FoodCandidate(id: "burger", macros: Macros(kcal: 650, protein: 30, carbs: 50, fat: 38), scalable: false)
    let dates = FoodCandidate(id: "dates", macros: Macros(kcal: 200, protein: 2, carbs: 54, fat: 0), scalable: true)
    let ricePlate = FoodCandidate(id: "rice-chicken-plate",
                                  macros: Macros(kcal: 550, protein: 32, carbs: 70, fat: 13), scalable: false)

    /// Every value counts alike: a plate that covers calories, protein, carbs and fat beats a food that
    /// covers only one of them.
    @Test func fillsEveryGapNotJustProtein() {
        let remaining = Macros(kcal: 650, protein: 35, carbs: 80, fat: 18)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [chicken, dates, yogurt, ricePlate])
        #expect(s.first?.id == "rice-chicken-plate")
        #expect(s.first?.reasons.contains(.fitsWhatsLeft) == true)
    }

    @Test func followsWhicheverValueIsShort() {
        let onlyProtein = Macros(kcal: 300, protein: 45, carbs: 4, fat: 6)
        #expect(MealSuggester.suggest(remaining: onlyProtein, candidates: [dates, chicken, ricePlate]).first?.id == "chicken")
        let onlyCarbs = Macros(kcal: 300, protein: 3, carbs: 70, fat: 2)
        #expect(MealSuggester.suggest(remaining: onlyCarbs, candidates: [chicken, dates, ricePlate]).first?.id == "dates")
    }

    @Test func steersAwayFromAValueAlreadyMet() {
        // Fat is used up: the burger, which carries 38 g of it, ranks last.
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 0)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [burger, dates, yogurt, chicken], limit: 4)
        #expect(s.last?.id == "burger")
        #expect(s.first { $0.id == "burger" }?.reasons.contains(.goesOver(.fat, grams: 38)) == true)
    }

    @Test func returnsAtMostLimitDistinctFoods() {
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 30)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [burger, dates, yogurt, chicken], limit: 3)
        #expect(s.count == 3)
        #expect(Set(s.map(\.id)).count == 3)
    }

    @Test func splitsBudgetAcrossMealsLeft() {
        // 60 g protein over 3 meals → 20 g for this meal: one yogurt is enough, no need to scale.
        let remaining = Macros(kcal: 1500, protein: 60, carbs: 150, fat: 40)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [yogurt], mealsLeft: 3)
        #expect(s.first?.servings == 1)
    }

    @Test func scalesServingToFillWhatsLeft() {
        let remaining = Macros(kcal: 800, protein: 40, carbs: 100, fat: 20)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [yogurt])
        #expect(s.first?.servings == 2)
        #expect(s.first?.macros.protein == 40)
    }

    @Test func oneSittingIsCappedInSize() {
        // A whole day left with one meal to go: without a cap the biggest serving wins; the sitting cap
        // keeps it to one normal plate, in the same proportions.
        let kabsa = FoodCandidate(id: "kabsa", macros: Macros(kcal: 400, protein: 20, carbs: 50, fat: 13), scalable: true)
        let remaining = Macros(kcal: 2400, protein: 150, carbs: 280, fat: 70)
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [kabsa]).first?.servings == 2)
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [kabsa], perSittingKcal: 450).first?.servings == 1)
        #expect(MealTime.perSittingKcal(targetKcal: 2500) == 1000)
        #expect(MealTime.perSittingKcal(targetKcal: 800) == 400)
    }

    @Test func nonScalableFoodsStayAtOneServing() {
        let remaining = Macros(kcal: 3000, protein: 100, carbs: 300, fat: 100)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [burger])
        #expect(s.first?.servings == 1)
    }

    @Test func respectsSlot() {
        let breakfastOnly = FoodCandidate(id: "oats", macros: Macros(kcal: 300, protein: 10, carbs: 54, fat: 5),
                                          scalable: true, slots: [.breakfast])
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 30)
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [breakfastOnly], slot: .dinner).isEmpty)
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [breakfastOnly], slot: .breakfast).count == 1)
    }

    @Test func familiarityBreaksCloseCalls() {
        var a = FoodCandidate(id: "a-tuna", macros: Macros(kcal: 120, protein: 26, carbs: 0, fat: 1), scalable: false)
        var b = FoodCandidate(id: "b-tuna", macros: Macros(kcal: 120, protein: 26, carbs: 0, fat: 1), scalable: false)
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 30)
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [b, a]).first?.id == "a-tuna") // tie → id
        a.familiarity = 0
        b.familiarity = 1
        #expect(MealSuggester.suggest(remaining: remaining, candidates: [a, b]).first?.id == "b-tuna")
    }

    @Test func reasonsNameNoSingleMacroUnlessItGoesOver() {
        let remaining = Macros(kcal: 650, protein: 35, carbs: 80, fat: 10)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [ricePlate, burger], limit: 2)
        let plate = s.first { $0.id == "rice-chicken-plate" }!.reasons
        #expect(plate.contains(.staysUnderCalories(kcalLeft: 100)))
        #expect(plate.contains(.goesOver(.fat, grams: 3)))
        let burgerReasons = s.first { $0.id == "burger" }!.reasons
        #expect(burgerReasons.contains(.goesOver(.fat, grams: 28)))
        #expect(!burgerReasons.contains(.fitsWhatsLeft))
    }

    @Test func skipsZeroCalorieCandidates() {
        let water = FoodCandidate(id: "water", macros: .zero, scalable: false)
        #expect(MealSuggester.suggest(remaining: Macros(kcal: 500, protein: 30, carbs: 50, fat: 10), candidates: [water]).isEmpty)
    }
}
