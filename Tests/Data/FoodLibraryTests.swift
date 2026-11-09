import Foundation
import Testing
@testable import Lift

@Suite("FoodLibrary — SPEC §10.2")
struct FoodLibraryTests {
    let library = try! FoodLibrary.loadBundled()

    @Test func bundledFoodsLoad() {
        #expect(library.foods.count >= 100)
        #expect(Set(library.foods.map(\.id)).count == library.foods.count)
        #expect(library.foods.allSatisfy { !$0.nameAr.isEmpty && !$0.nameEn.isEmpty && !$0.servings.isEmpty })
    }

    @Test func macrosScaleByGrams() throws {
        let chicken = try #require(library.food(id: "chicken-breast-grilled"))
        let m = chicken.macros(grams: 150)
        #expect(abs(m.protein - 46.5) < 0.001)
        #expect(abs(m.kcal - 247.5) < 0.001)
    }

    @Test func searchesEnglish() {
        #expect(library.search("chicken").first?.nameEn.lowercased().hasPrefix("chicken") == true)
        #expect(library.search("greek yog").map(\.id).contains("greek-yogurt-nonfat"))
    }

    @Test func searchesArabicIgnoringLetterVariants() {
        #expect(library.search("دجاج").count >= 3)
        // ة typed as ه, ى typed for ي, and a hamza-less alef all still match.
        #expect(library.search("زبادي يوناني").map(\.id).contains("greek-yogurt-nonfat"))
        #expect(library.search("شوربه عدس").map(\.id).contains("lentil-soup"))
        #expect(library.search("دجاج مشوى").map(\.id).contains("chicken-breast-grilled"))
        #expect(library.search("افوكادو").map(\.id) == ["avocado"])
    }

    @Test func normalizationRules() {
        #expect(SearchText.normalize("أَحْمَد") == "احمد")
        #expect(SearchText.normalize("إآٱ") == "ااا")
        #expect(SearchText.normalize("مدرسة") == SearchText.normalize("مدرسه"))
        #expect(SearchText.normalize("على") == SearchText.normalize("علي"))
        #expect(SearchText.normalize("Crème  Brûlée!") == "creme brulee")
        #expect(SearchText.normalize("كـــبسة") == "كبسه")
    }

    @Test func emptyQueryReturnsFoods() {
        #expect(library.search("   ", limit: 5).count == 5)
    }

    @Test func suggestableFoodsExcludeOilsAndSweets() {
        let suggestable = Set(library.foods.filter(\.suggest).map(\.category))
        #expect(!suggestable.contains(.sweets))
        #expect(!suggestable.contains(.fats) || library.foods.filter { $0.suggest && $0.category == .fats }.map(\.id) == ["avocado"])
    }
}

@Suite("MealTime — SPEC §12")
struct MealTimeTests {
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func at(_ hour: Int) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour))!
    }

    @Test(arguments: [(3, MealSlot.snack), (4, .breakfast), (10, .breakfast), (11, .lunch), (15, .lunch),
                      (16, .dinner), (21, .dinner), (22, .snack), (23, .snack)])
    func defaultSlotFollowsTheClock(hour: Int, slot: MealSlot) {
        #expect(MealTime.defaultSlot(at: at(hour), calendar: utc) == slot)
    }

    @Test func occasionsLeftShrinkThroughTheDay() {
        #expect(MealTime.occasionsLeft(now: at(9), calendar: utc) == 2)
        #expect(MealTime.occasionsLeft(now: at(14), calendar: utc) == 1)
        #expect(MealTime.occasionsLeft(now: at(22), calendar: utc) == 0)
    }

    @Test func perSittingProtein() {
        #expect(MealTime.perSittingProtein(weightKg: 86) == 47)
        #expect(MealTime.perSittingProtein(weightKg: 45) == 30)
    }
}
