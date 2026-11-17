import Foundation
import Testing
@testable import Lift

@Suite("Meal AI request and answer — SPEC §18.3")
struct MealAITests {
    let library = try! FoodLibrary.loadBundled()

    @Test func requestCarriesCatalogueToolsAndFallback() throws {
        let body = ClaudeMealAI.body(model: .opus, webSearch: true, text: "مطبق لحم", photoJPEG: Data([1, 2, 3]),
                               mode: .meal, library: library, ownFoods: [], now: .now, languageCode: "ar")
        #expect(body["model"]?.string == "claude-opus-5-5")
        #expect(body["fallbacks"]?.string == "default")
        #expect(body["thinking"] == nil)                       // adaptive by default
        let tools = try #require(body["tools"]?.array)
        #expect(tools.map { $0["name"]?.string } == ["web_search", "record_meal"])
        #expect(tools[0]["type"]?.string == "web_search_20260209")
        #expect(tools[1]["strict"] == .bool(true))
        #expect(body["tool_choice"]?["type"]?.string == "auto")   // forced tool use is rejected on Opus 5.5
        let system = try #require(body["system"]?.array)
        #expect(system[1]["cache_control"]?["type"]?.string == "ephemeral")
        #expect(system[1]["text"]?.string?.contains("chicken-kabsa | Chicken kabsa") == true)
        let content = try #require(body["messages"]?.array?.first?["content"]?.array)
        #expect(content.first?["type"]?.string == "image")
        #expect(content.last?["text"]?.string?.contains("What was eaten: مطبق لحم") == true)
    }

    @Test func haikuUsesBasicSearchAndNoFallback() {
        let body = ClaudeMealAI.body(model: .haiku, webSearch: true, text: "x", photoJPEG: nil, mode: .label,
                               library: library, ownFoods: [], now: .now, languageCode: "en")
        #expect(body["fallbacks"] == nil)
        #expect(body["tools"]?.array?.first?["type"]?.string == "web_search_20250305")
        #expect(body["messages"]?.array?.first?["content"]?.array?.last?["text"]?.string?
            .contains("nutrition facts label") == true)
        let noSearch = ClaudeMealAI.body(model: .opus, webSearch: false, text: "x", photoJPEG: nil, mode: .meal,
                                   library: library, ownFoods: [], now: .now, languageCode: "en")
        #expect(noSearch["tools"]?.array?.count == 1)
    }

    @Test func readsTheRecordMealCall() throws {
        let json = """
        {"stop_reason": "tool_use", "content": [
          {"type": "text", "text": ""},
          {"type": "tool_use", "id": "t1", "name": "record_meal", "input": {
            "items": [
              {"name_en": "Meat mutabbaq", "name_ar": "مطبق لحم", "food_id": null, "quantity": 1,
               "unit_en": "piece", "unit_ar": "قطعة", "grams_per_unit": 220,
               "per_100g": {"kcal": 265, "protein": 11, "carbs": 24, "fat": 14},
               "source": "estimate", "note": "typical recipe"},
              {"name_en": "Karak tea", "name_ar": "شاي كرك", "food_id": "karak-tea", "quantity": 1,
               "unit_en": "cup", "unit_ar": "كوب", "grams_per_unit": 150,
               "per_100g": {"kcal": 60, "protein": 2, "carbs": 9, "fat": 2},
               "source": "catalogue", "note": "catalogue"}],
            "slot": "dinner", "question": null}}]}
        """
        let response = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let result = try ClaudeMealAI.result(from: response)
        #expect(result.items.count == 2)
        #expect(result.items[0].foodId == nil)
        #expect(result.items[0].per100g.protein == 11)
        #expect(result.items[1].foodId == "karak-tea")
        #expect(result.slot == .dinner)
        #expect(result.question == nil)
    }

    @Test func noToolCallIsNoResult() throws {
        let response = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"stop_reason":"end_turn","content":[{"type":"text","text":"hi"}]}"#.utf8))
        #expect(throws: AIError.noResult) { try ClaudeMealAI.result(from: response) }
    }

    @Test func openFoodFactsProduct() throws {
        let json = """
        {"status": 1, "product": {"product_name": "Greek yoghurt", "product_name_ar": "زبادي يوناني",
         "brands": "Almarai, Other", "serving_quantity": 170,
         "nutriments": {"energy-kcal_100g": 97, "proteins_100g": 9, "carbohydrates_100g": 3.6, "fat_100g": 5}}}
        """
        let p = try OpenFoodFacts.parse(Data(json.utf8), code: "6281007")
        #expect(p.nameAr == "زبادي يوناني")
        #expect(p.brand == "Almarai")
        #expect(p.per100g == Macros(kcal: 97, protein: 9, carbs: 3.6, fat: 5))
        #expect(p.servingGrams == 170)
        #expect(throws: OpenFoodFacts.LookupError.notFound) {
            try OpenFoodFacts.parse(Data(#"{"status":0}"#.utf8), code: "1")
        }
        let kj = #"{"status":1,"product":{"product_name":"Bar","nutriments":{"energy_100g":1674}}}"#
        #expect(try OpenFoodFacts.parse(Data(kj.utf8), code: "2").per100g.kcal == 400)
    }
}

@Suite("Meal draft — SPEC §18.1")
struct MealDraftTests {
    let library = try! FoodLibrary.loadBundled()

    func ai(foodId: String?, source: String = "estimate", kcal: Double = 300) -> AIMealItem {
        AIMealItem(nameEn: "Thing", nameAr: "شيء", foodId: foodId, quantity: 2, unitEn: "piece", unitAr: "قطعة",
                   gramsPerUnit: 120, per100g: Macros(kcal: kcal, protein: 10, carbs: 30, fat: 12),
                   source: source, note: "typical recipe")
    }

    @Test func libraryIdUsesTheLibrarysValues() throws {
        let item = MealDraftBuilder.item(from: ai(foodId: "chicken-kabsa"), library: library, ownFoods: [])
        let kabsa = try #require(library.food(id: "chicken-kabsa"))
        #expect(item.ref == "lib:chicken-kabsa")
        #expect(item.per100g == kabsa.per100g)          // not the AI's numbers
        #expect(item.source == .library)
        #expect(item.grams == 240)
        #expect(item.nameAr == kabsa.nameAr)
        let prefixed = MealDraftBuilder.item(from: ai(foodId: "lib:chicken-kabsa"), library: library, ownFoods: [])
        #expect(prefixed.ref == "lib:chicken-kabsa")
    }

    /// No amount said (0): the owner is asked, with one egg as the unit — never a quarter egg (23 kcal).
    @Test func zeroQuantityAsksForTheAmount() throws {
        var egg = ai(foodId: "fried-egg")
        egg.quantity = 0
        egg.gramsPerUnit = 46
        let item = MealDraftBuilder.item(from: egg, library: library, ownFoods: [])
        #expect(item.quantity == 1)
        #expect(item.grams == 46)
        #expect(item.needsAmount)
        #expect(Int(item.macros.kcal.rounded()) == 90)

        egg.gramsPerUnit = 0
        let noGrams = MealDraftBuilder.item(from: egg, library: library, ownFoods: [])
        #expect(noGrams.grams == 46)                     // the library's "1 egg"

        egg.quantity = 2                                 // "2 eggs", unit weight left out: the library's egg
        let two = MealDraftBuilder.item(from: egg, library: library, ownFoods: [])
        #expect(!two.needsAmount)
        #expect(two.grams == 92)
    }

    @Test func unmatchedPartsKeepTheirAmounts() {
        let m = MealMatcher(library: library).match("بيضتين مقلي و2 معصوب")
        #expect(m.items.first?.food?.ref == "lib:fried-egg")
        #expect(MealCaptureModel.unmatchedText(m) == "2 معصوب")
    }

    @Test func estimatesKeepTheAIsValues() {
        let item = MealDraftBuilder.item(from: ai(foodId: "no-such-food", source: "web"), library: library, ownFoods: [])
        #expect(item.ref == nil)
        #expect(item.source == .web)
        #expect(item.macros.protein == 24)               // 10 g/100 g × 240 g
        let noKcal = MealDraftBuilder.item(from: ai(foodId: nil, kcal: 0), library: library, ownFoods: [])
        #expect(noKcal.per100g.kcal == 268)              // 4×10 + 4×30 + 9×12
    }

    @Test func barcodeProductStartsWithItsServing() {
        let product = BarcodeProduct(code: "123", nameEn: "Greek yoghurt", nameAr: "زبادي يوناني", brand: "Almarai",
                                     per100g: Macros(kcal: 97, protein: 9, carbs: 3.6, fat: 5), servingGrams: 170)
        let item = MealDraftBuilder.item(from: product)
        #expect(item.grams == 170)
        #expect(item.barcode == "123")
        #expect(item.nameAr == "Almarai زبادي يوناني")
        #expect(abs(item.macros.protein - 15.3) < 0.001)
    }

    @Test func matchedItemsBecomeDraftItems() throws {
        let m = MealMatcher(library: library).match("صحن كبسة دجاج وسط")
        let item = try #require(m.items.first.flatMap(MealDraftBuilder.item(from:)))
        #expect(item.source == .library)
        #expect(item.grams == 400)
        #expect(item.servings.contains(item.serving))
    }
}
