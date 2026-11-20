import Testing
@testable import Lift

@Suite("On-device meal idea check — phase 2 #12")
struct MealIdeaTests {
    let candidates = [
        MealIdeaCandidate(id: "lib:chicken", macros: Macros(kcal: 300, protein: 45, carbs: 0, fat: 12)),
        MealIdeaCandidate(id: "lib:rice", macros: Macros(kcal: 200, protein: 4, carbs: 44, fat: 1)),
        MealIdeaCandidate(id: "lib:salad", macros: Macros(kcal: 50, protein: 2, carbs: 8, fat: 1)),
        MealIdeaCandidate(id: "lib:yogurt", macros: Macros(kcal: 100, protein: 17, carbs: 6, fat: 0)),
    ]
    let remaining = Macros(kcal: 700, protein: 60, carbs: 80, fat: 20)

    @Test func valuesComeFromTheListNotTheModel() {
        let idea = MealIdeaCheck.check(ids: ["lib:chicken", "lib:rice"], candidates: candidates, remaining: remaining)
        #expect(idea?.ids == ["lib:chicken", "lib:rice"])
        #expect(idea?.total == Macros(kcal: 500, protein: 49, carbs: 44, fat: 13))
    }

    @Test func unknownAndRepeatedIdsAreDroppedAndAtMostThreeKept() {
        let idea = MealIdeaCheck.check(ids: ["lib:pizza", " lib:salad", "lib:salad", "lib:yogurt", "lib:rice", "lib:chicken"],
                                       candidates: candidates, remaining: remaining)
        #expect(idea?.ids == ["lib:salad", "lib:yogurt", "lib:rice"])
        #expect(MealIdeaCheck.check(ids: ["lib:pizza"], candidates: candidates, remaining: remaining) == nil)
        #expect(MealIdeaCheck.check(ids: [], candidates: candidates, remaining: remaining) == nil)
    }

    @Test func ideaMustFitWhatIsLeft() {
        // 550 kcal against 400 left: allowance is max(40, 100) → up to 500.
        let small = Macros(kcal: 400, protein: 40, carbs: 40, fat: 10)
        #expect(MealIdeaCheck.check(ids: ["lib:chicken", "lib:rice", "lib:salad"], candidates: candidates, remaining: small) == nil)
        #expect(MealIdeaCheck.check(ids: ["lib:chicken", "lib:rice"], candidates: candidates, remaining: small) != nil)
        #expect(MealIdeaCheck.check(ids: ["lib:salad"], candidates: candidates, remaining: Macros(kcal: 0)) == nil)
    }
}
