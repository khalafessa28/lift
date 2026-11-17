import Foundation
import Testing
@testable import Lift

/// The whole road from a described meal to kcal: list foods are always grams × the list's per-100 g values.
@Suite("Meal calculation — real phrases, SPEC §18")
@MainActor
struct MealCalculationTests {
    let library = try! FoodLibrary.loadBundled()
    var matcher: MealMatcher { MealMatcher(library: library) }

    /// Matches `text`, turns it into draft items and checks each against the list: ref, grams, kcal.
    func expectDraft(_ text: String, _ expected: [(ref: String, grams: Double, needsAmount: Bool)],
                     sourceLocation: SourceLocation = #_sourceLocation) {
        let items = matcher.match(text).items.compactMap(MealDraftBuilder.item(from:))
        #expect(items.map(\.ref) == expected.map(\.ref), "\(text)", sourceLocation: sourceLocation)
        for (item, want) in zip(items, expected) {
            let food = library.food(ref: item.ref)
            #expect(item.grams == want.grams, "\(text): \(want.ref)", sourceLocation: sourceLocation)
            #expect(item.needsAmount == want.needsAmount, "\(text): \(want.ref)", sourceLocation: sourceLocation)
            #expect(item.per100g == food?.per100g, sourceLocation: sourceLocation)
            let kcal = (food?.per100g.kcal ?? 0) * want.grams / 100
            #expect(abs(item.macros.kcal - kcal) < 0.001, "\(text)", sourceLocation: sourceLocation)
        }
    }

    @Test func arabicPhrases() {
        expectDraft("بيض مقلي", [("lib:fried-egg", 46, true)])            // no amount said: asked, one egg as the unit
        expectDraft("بيضتين", [("lib:egg-boiled", 100, false)])
        expectDraft("بيضتين مقلي", [("lib:fried-egg", 92, false)])
        expectDraft("صحن كبسة دجاج", [("lib:chicken-kabsa", 400, false)])  // 660 kcal, the list's medium plate
        expectDraft("صحن كبسة دجاج صغير", [("lib:chicken-kabsa", 250, false)])
        expectDraft("كوب حليب", [("lib:milk-full", 244, false)])
        expectDraft("200 غ رز", [("lib:rice-white", 200, false)])          // 260 kcal
        expectDraft("٢٠٠ غرام رز", [("lib:rice-white", 200, false)])
        expectDraft("لبنه وزيت زيتون وخبز", [("lib:labneh", 30, true), ("lib:olive-oil", 13.5, true),
                                            ("lib:arabic-bread", 60, true)])
    }

    @Test func englishPhrases() {
        expectDraft("fried egg", [("lib:fried-egg", 46, false)])
        expectDraft("2 eggs", [("lib:egg-boiled", 100, false)])
        expectDraft("a plate of chicken kabsa", [("lib:chicken-kabsa", 400, false)])
        // Was rice cakes (387 kcal/100 g): 774 kcal for 200 g of rice instead of 260.
        expectDraft("200 g rice", [("lib:rice-white", 200, false)])
        expectDraft("rice 200g", [("lib:rice-white", 200, false)])
        // Was skim milk in English and full fat in Arabic for the same words.
        expectDraft("a glass of milk", [("lib:milk-full", 244, false)])
    }

    /// Equal scores used to fall to Swift's unstable sort: the same words could give another food.
    @Test func sameWordsAlwaysGiveTheSameFood() {
        for text in ["حليب", "milk", "رز", "rice", "خبز", "دجاج", "بيض"] {
            let first = matcher.match(text).items.first?.food?.ref
            for _ in 0..<20 { #expect(MealMatcher(library: library).match(text).items.first?.food?.ref == first, "\(text)") }
        }
    }

    // MARK: AI answers

    func ai(_ id: String?, quantity: Double, unitEn: String, unitAr: String, grams: Double,
            kcal: Double = 200) -> AIMealItem {
        AIMealItem(nameEn: "Food", nameAr: "أكل", foodId: id, quantity: quantity, unitEn: unitEn, unitAr: unitAr,
                   gramsPerUnit: grams, per100g: Macros(kcal: kcal, protein: 10, carbs: 20, fat: 8),
                   source: "estimate", note: "")
    }

    func draft(_ item: AIMealItem) -> DraftItem {
        MealDraftBuilder.item(from: item, library: library, ownFoods: [])
    }

    /// "200 g" read as 200 units of 200 g was 40 kg of rice (52,000 kcal).
    @Test func gramUnitsAreTheAmountItself() {
        #expect(draft(ai("rice-white", quantity: 200, unitEn: "g", unitAr: "غ", grams: 200)).grams == 200)
        #expect(draft(ai("rice-white", quantity: 200, unitEn: "g", unitAr: "غ", grams: 1)).grams == 200)
        #expect(draft(ai("rice-white", quantity: 1, unitEn: "g", unitAr: "غ", grams: 200)).grams == 200)
        #expect(draft(ai("rice-white", quantity: 1, unitEn: "200 g", unitAr: "200 غ", grams: 200)).grams == 200)
        #expect(draft(ai(nil, quantity: 300, unitEn: "ml", unitAr: "مل", grams: 300)).grams == 300)
        #expect(draft(ai(nil, quantity: 0.5, unitEn: "kg", unitAr: "كيلو", grams: 1000)).grams == 500)
        let rice = draft(ai("rice-white", quantity: 200, unitEn: "g", unitAr: "غ", grams: 200))
        #expect(abs(rice.macros.kcal - 260) < 0.001)                   // the list's 130 kcal/100 g
    }

    /// A list food uses the list's serving when the AI's unit names one, not the AI's weight for it.
    @Test func listFoodsUseTheListsServings() {
        let kabsa = draft(ai("chicken-kabsa", quantity: 1, unitEn: "medium plate", unitAr: "صحن وسط", grams: 700))
        #expect(kabsa.grams == 400)
        let large = draft(ai("chicken-kabsa", quantity: 1, unitEn: "large plate", unitAr: "صحن كبير", grams: 900))
        #expect(large.grams == 550)
        let eggs = draft(ai("fried-egg", quantity: 2, unitEn: "egg", unitAr: "بيضة", grams: 60))
        #expect(eggs.grams == 92)
        #expect(abs(eggs.macros.kcal - 180.32) < 0.001)
        let pair = draft(ai("fried-egg", quantity: 1, unitEn: "2 eggs", unitAr: "بيضتان", grams: 100))
        #expect(pair.grams == 46)                                      // "2 eggs" is not one unit
        let milk = draft(ai("milk-full", quantity: 1, unitEn: "cup", unitAr: "كوب", grams: 300))
        #expect(milk.grams == 244)
        // A unit the list doesn't have keeps the AI's weight for it.
        let bowl = draft(ai("rice-white", quantity: 1, unitEn: "bowl", unitAr: "زبدية", grams: 250))
        #expect(bowl.grams == 250)
    }

    /// A list id means the list's verified values, whatever the AI said; an estimate that doesn't add up
    /// is flagged on the draft (SPEC §18.3).
    @Test func listValuesWinAndOddEstimatesAreFlagged() {
        let rice = draft(ai("rice-white", quantity: 1, unitEn: "cup", unitAr: "كوب", grams: 158, kcal: 500))
        #expect(rice.per100g.kcal == 130)
        #expect(rice.source == .library && rice.issues.isEmpty)

        let fine = draft(ai(nil, quantity: 1, unitEn: "piece", unitAr: "قطعة", grams: 100))
        #expect(fine.issues.isEmpty)
        let odd = draft(ai(nil, quantity: 1, unitEn: "piece", unitAr: "قطعة", grams: 100, kcal: 90))
        #expect(odd.issues == [.kcalMismatch(stated: 90, fromMacros: 192)])
        let huge = draft(ai(nil, quantity: 3, unitEn: "plate", unitAr: "صحن", grams: 900))
        #expect(huge.issues == [.portionTooLarge(grams: 2700)])
    }

    @Test func noAmountIsAskedWithASensibleUnit() {
        let kabsa = draft(ai("chicken-kabsa", quantity: 0, unitEn: "medium plate", unitAr: "صحن وسط", grams: 400))
        #expect(kabsa.needsAmount)
        #expect(kabsa.serving.grams == 400)
        // No unit weight from the AI: 100 g as the unit and the owner is asked, never a 1 g "portion".
        let unknown = draft(ai(nil, quantity: 2, unitEn: "piece", unitAr: "قطعة", grams: 0))
        #expect(unknown.needsAmount)
        #expect(unknown.serving.grams == 100)
        #expect(unknown.servings.count == 1)
    }

    // MARK: Typing grams

    @Test func typedGrams() {
        let cases: [(String, Double?)] = [
            ("150", 150), ("١٥٠", 150), ("۱۵۰", 150), ("٢٥٫٥", 25.5), ("25.5", 25.5), ("25,5", 25.5),
            ("1,000", 1000), ("1٬000", 1000), ("١٬٠٠٠", 1000), ("150 غ", 150), ("150g", 150), ("150 g", 150),
            (" ١٢٠ ", 120), ("\u{200F}١٢٠", 120), ("120.", 120), ("", nil), ("غ", nil), ("0", nil), ("abc", nil),
        ]
        for (text, want) in cases { #expect(MealTextParser.typedGrams(text) == want, "\(text)") }
    }

    @Test func typedGramsCountTowardTheTotal() throws {
        let capture = MealCaptureModel(date: .now, slot: .lunch)
        capture.items = matcher.match("بيض مقلي وصحن كبسة دجاج").items.compactMap(MealDraftBuilder.item(from:))
        #expect(capture.missingAmounts == 1)
        #expect(abs(capture.totals.kcal - 660) < 0.001)                // the egg isn't counted yet
        capture.items[0].setGrams(try #require(MealTextParser.typedGrams("١٠٠")))
        #expect(capture.missingAmounts == 0)
        #expect(capture.items[0].grams == 100)
        #expect(abs(capture.totals.kcal - 856) < 0.001)                // 196 + 660
    }
}
