import Testing
@testable import Lift

@Suite("MealSuggester — SPEC §11.3")
struct MealSuggesterTests {
    // Per serving.
    let chicken = FoodCandidate(id: "chicken", macros: Macros(kcal: 248, protein: 46, carbs: 0, fat: 5), scalable: true)
    let yogurt = FoodCandidate(id: "greek-yogurt", macros: Macros(kcal: 146, protein: 20, carbs: 8, fat: 4), scalable: true)
    let burger = FoodCandidate(id: "burger", macros: Macros(kcal: 650, protein: 30, carbs: 50, fat: 38), scalable: false)
    let dates = FoodCandidate(id: "dates", macros: Macros(kcal: 200, protein: 2, carbs: 54, fat: 0), scalable: true)

    @Test func prefersLeanProteinWhenProteinIsShort() {
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 10)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [burger, dates, yogurt, chicken])
        #expect(s.map(\.id).prefix(2) == ["chicken", "greek-yogurt"])
        #expect(s.last?.id != "chicken")
        #expect(!s.prefix(2).contains { $0.id == "burger" })
    }

    @Test func returnsAtMostLimitDistinctFoods() {
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 30)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [burger, dates, yogurt, chicken], limit: 3)
        #expect(s.count == 3)
        #expect(Set(s.map(\.id)).count == 3)
    }

    @Test func splitsBudgetAcrossMealsLeft() {
        // 60 g protein over 3 meals → 20 g for this meal: one yogurt is a full fill, no need to scale.
        let remaining = Macros(kcal: 1500, protein: 60, carbs: 150, fat: 40)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [yogurt], mealsLeft: 3)
        #expect(s.first?.servings == 1)
    }

    @Test func scalesServingToFillProteinWhenRoomAllows() {
        let remaining = Macros(kcal: 800, protein: 40, carbs: 100, fat: 20)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [yogurt])
        #expect(s.first?.servings == 2)
        #expect(s.first?.macros.protein == 40)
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

    @Test func reasonsDescribeTheFit() {
        let remaining = Macros(kcal: 900, protein: 60, carbs: 100, fat: 10)
        let s = MealSuggester.suggest(remaining: remaining, candidates: [chicken, burger], limit: 2)
        let chickenReasons = s.first { $0.id == "chicken" }!.reasons
        #expect(chickenReasons.contains(.highProteinDensity))
        #expect(chickenReasons.contains { if case .fillsProtein = $0 { true } else { false } })
        let burgerReasons = s.first { $0.id == "burger" }!.reasons
        #expect(burgerReasons.contains(.goesOverFat(grams: 28)))
    }

    @Test func skipsZeroCalorieCandidates() {
        let water = FoodCandidate(id: "water", macros: .zero, scalable: false)
        #expect(MealSuggester.suggest(remaining: Macros(kcal: 500, protein: 30, carbs: 50, fat: 10), candidates: [water]).isEmpty)
    }
}
