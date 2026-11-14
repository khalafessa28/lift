import Foundation
import Testing
@testable import Lift

@Suite("MealTextParser — SPEC §18.2")
struct MealTextParserTests {
    let known: (String) -> Bool = { ["بيضه", "تمره", "دجاج", "ارز"].contains($0) }

    func phrase(_ text: String) -> MealPhrase {
        MealTextParser.phrase(MealTextParser.tokens(text), isKnown: known)
    }

    @Test func amountsUnitsAndSizes() {
        let a = phrase("صحن كبسة وسط")
        #expect(a.unit == .plate)
        #expect(a.size == .medium)
        #expect(a.quantity == nil)
        #expect(a.foodWords == ["كبسه"])

        let b = phrase("200غ رز")
        #expect(b.grams == 200)
        #expect(b.foodWords == ["رز"])

        let c = phrase("٢ كوب حليب")
        #expect(c.quantity == 2)
        #expect(c.unit == .cup)

        let d = phrase("صحن ونص")
        #expect(d.quantity == 1.5)

        let e = phrase("half a litre of water")
        #expect(e.grams == 500)
        #expect(e.foodWords == ["water"])

        let f = phrase("ملعقة صغيرة سكر")
        #expect(f.unit == .teaspoon)
        #expect(f.size == nil)
    }

    @Test func arabicDualMeansTwo() {
        let eggs = phrase("بيضتين")
        #expect(eggs.quantity == 2)
        #expect(eggs.foodWords == ["بيضه"])
        let cups = phrase("كوبين شاي")
        #expect(cups.quantity == 2)
        #expect(cups.unit == .cup)
        #expect(cups.foodWords == ["شاي"])
    }

    @Test func fillerAndSlotWordsAreDropped() {
        let p = phrase("أكلت على الفطور 3 تمرات")
        #expect(p.foodWords == ["تمرات"])
        #expect(p.quantity == 3)
        #expect(MealTextParser.slot(in: "أكلت على الفطور 3 تمرات") == .breakfast)
        #expect(MealTextParser.slot(in: "chicken for lunch") == .lunch)
        #expect(MealTextParser.slot(in: "رز ودجاج") == nil)
    }

    @Test func conjunctionsSplitOnlyBeforeKnownWords() {
        let words = MealTextParser.tokens("رز ودجاج وسط وورق عنب")
        let groups = MealTextParser.splitConjunctions(words, isKnown: { ["ارز", "رز", "دجاج"].contains($0) })
        #expect(groups == [["رز"], ["دجاج", "وسط", "وورق", "عنب"]])
        #expect(MealTextParser.segments("بيض، خبز + شاي\nتمر, 1,5 كوب") == ["بيض", "خبز", "شاي", "تمر", "1,5 كوب"])
    }
}

@Suite("MealMatcher — SPEC §18.2")
struct MealMatcherTests {
    let matcher = MealMatcher(library: try! FoodLibrary.loadBundled())

    func only(_ text: String) -> MatchedItem? {
        let m = matcher.match(text)
        #expect(m.items.count == 1)
        return m.items.first
    }

    @Test func dishAndDrinkInOneSentence() throws {
        let m = matcher.match("صحن كبسة دجاج وسط وكوب لبن")
        #expect(m.isComplete)
        #expect(m.items.map { $0.food?.ref } == ["lib:chicken-kabsa", "lib:laban-drink"])
        #expect(m.items[0].grams == 400)
        #expect(m.items[1].grams == 240)
        #expect(!m.items[0].amountAssumed)
    }

    @Test func gramsAndAssumedPortions() throws {
        let m = matcher.match("200 غرام رز وصدر دجاج")
        #expect(m.items.map { $0.food?.ref } == ["lib:rice-white", "lib:chicken-breast-grilled"])
        #expect(m.items[0].grams == 200)
        #expect(m.items[1].amountAssumed)
        #expect(m.items[1].grams == 150)   // the default serving
    }

    @Test func aDishNamedWithAndStaysOneItem() throws {
        let item = try #require(only("صحن رز ودجاج كبير"))
        #expect(item.food?.ref == "lib:rice-chicken-plate")
        #expect(item.grams == 550)
    }

    @Test func dualPluralAndFractionServings() throws {
        let eggs = try #require(only("بيضتين"))
        #expect(eggs.food?.ref == "lib:egg-boiled")
        #expect(eggs.grams == 100)

        let dates = try #require(only("ثلاث تمرات"))
        #expect(dates.food?.ref == "lib:dates")
        #expect(dates.grams == 30)

        let quarter = try #require(only("ربع دجاج"))
        #expect(quarter.food?.ref == "lib:chicken-roasted-skin")
        #expect(quarter.grams == 180)
    }

    @Test func pluralsPickTheSingleServing() throws {
        let dates = try #require(MealMatcher(library: try FoodLibrary.loadBundled()).match("3 dates").items.first)
        #expect(dates.serving.nameEn == "1 date")
        #expect(dates.quantity == 3)
        #expect(MealMatcher.similar("dates", "date"))
        #expect(MealMatcher.similar("تمرات", "تمره"))
        #expect(!MealMatcher.similar("مطبق", "مطبوخ"))
        #expect(!MealMatcher.similar("laban", "labneh"))
    }

    @Test func englishAndSlot() {
        let m = matcher.match("2 eggs and a cup of laban for breakfast")
        #expect(m.slot == .breakfast)
        #expect(m.items.map { $0.food?.ref } == ["lib:egg-boiled", "lib:laban-drink"])
        #expect(m.items.map(\.grams) == [100, 240])
    }

    /// "وزيت" in the omelette's name ("بيضتان وزيت قليل") must not count as a food word.
    /// "بيضة" is one egg; "بيض" says no amount, so the owner is asked (no guessed 2 eggs).
    @Test func singularIsOneCollectiveAsks() {
        let one = matcher.match("بيضة مقلية").items
        #expect(one.first?.quantity == 1)
        #expect(one.first?.amountAssumed == false)
        #expect(matcher.match("بيض مقلي").items.first?.amountAssumed == true)
        #expect(matcher.match("fried egg").items.first?.amountAssumed == false)
        #expect(matcher.match("eggs").items.first?.amountAssumed == true)
        #expect(matcher.match("تمر").items.first?.amountAssumed == true)
        #expect(matcher.match("كبسة دجاج").items.first?.amountAssumed == true)
    }

    @Test func andGluedToALibraryWordStillSplits() {
        let m = matcher.match("لبنه وزيت زيتون وخبز")
        #expect(m.items.map { $0.food?.ref } == ["lib:labneh", "lib:olive-oil", "lib:arabic-bread"])
    }

    @Test func unknownFoodIsLeftForTheAssistant() throws {
        let m = matcher.match("مطبق لحم وكوب شاي كرك")
        #expect(!m.isComplete)
        #expect(m.unmatched.map(\.text) == ["مطبق لحم"])
        #expect(m.items.last?.food?.ref == "lib:karak-tea")
    }

    @Test func ownFoodsAndBoostsWin() {
        let mine = MatchableFood(ref: "custom:abc", nameEn: "Mum's chicken kabsa", nameAr: "كبسة دجاج أمي",
                                 per100g: Macros(kcal: 180, protein: 10, carbs: 22, fat: 6),
                                 servings: [LibraryServing(nameEn: "plate", nameAr: "صحن", grams: 450)])
        let library = try! FoodLibrary.loadBundled()
        let withBoost = MealMatcher(library: library, extra: [mine], boosts: ["custom:abc": 1])
        #expect(withBoost.match("كبسة دجاج").items.first?.food?.ref == "custom:abc")
    }
}
