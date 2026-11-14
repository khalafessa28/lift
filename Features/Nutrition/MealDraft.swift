import Foundation

/// Where an item's values come from, shown as a badge on the draft (SPEC §18.1).
enum DraftSource: String, Sendable {
    case library, myFood, estimate, web, label, barcode
}

/// One food of a meal waiting for the owner's "Log".
struct DraftItem: Identifiable, Equatable, Sendable {
    var id = UUID()
    var nameEn: String
    var nameAr: String
    /// `lib:` or `custom:` when the food is already known.
    var ref: String?
    var per100g: Macros
    /// Portions to choose from; the current one is `serving`.
    var servings: [LibraryServing]
    var serving: LibraryServing
    var quantity: Double
    var source: DraftSource
    var note = ""
    /// Nothing about the amount was said: the owner enters it before the meal can be logged.
    var needsAmount = false
    var barcode: String?
    var allergens: Set<Allergen> = []
    /// The model that read this item, when the AI did.
    var aiModel: AIModel?

    var grams: Double { serving.grams * quantity }
    var macros: Macros { per100g * (grams / 100) }
}

/// Turns parser, AI and barcode results into draft items, and logs a confirmed draft (SPEC §18.1).
enum MealDraftBuilder {
    static func item(from matched: MatchedItem) -> DraftItem? {
        guard let food = matched.food else { return nil }
        var servings = food.servings
        if !servings.contains(matched.serving) { servings.insert(matched.serving, at: 0) }
        return DraftItem(nameEn: food.nameEn, nameAr: food.nameAr, ref: food.ref, per100g: food.per100g,
                         servings: servings, serving: matched.serving, quantity: matched.quantity,
                         source: food.ref.hasPrefix(FoodRef.customPrefix) ? .myFood : .library,
                         needsAmount: matched.amountAssumed, allergens: food.allergens)
    }

    /// An AI item. A library or my-food id means that food's own values are used, not the AI's.
    static func item(from ai: AIMealItem, library: FoodLibrary, ownFoods: [MatchableFood]) -> DraftItem {
        let portion = LibraryServing(nameEn: ai.unitEn, nameAr: ai.unitAr, grams: max(1, ai.gramsPerUnit))
        // 0 means the amount wasn't said: the owner enters it (never a guess, never a quarter portion).
        let countMissing = ai.quantity <= 0
        let quantity = countMissing ? 1 : max(0.25, ai.quantity)
        if let id = ai.foodId {
            let known = library.food(id: FoodRef.libraryId(id) ?? id)?.matchable ?? ownFoods.first { $0.ref == id }
            if let food = known {
                let serving = ai.gramsPerUnit > 0 ? portion : food.defaultServing
                var servings = food.servings
                if !servings.contains(serving) { servings.insert(serving, at: 0) }
                return DraftItem(nameEn: food.nameEn, nameAr: food.nameAr, ref: food.ref, per100g: food.per100g,
                                 servings: servings, serving: serving, quantity: quantity,
                                 source: food.ref.hasPrefix(FoodRef.customPrefix) ? .myFood : .library,
                                 needsAmount: countMissing, allergens: food.allergens)
            }
        }
        var per100g = ai.per100g
        if per100g.kcal <= 0 { per100g.kcal = per100g.kcalFromMacros.rounded() }
        let source: DraftSource = switch ai.source {
        case "web": .web
        case "label": .label
        default: .estimate
        }
        return DraftItem(nameEn: ai.nameEn, nameAr: ai.nameAr, per100g: per100g,
                         servings: [portion, MealMatcher.gramServing(100)], serving: portion, quantity: quantity,
                         source: source, note: ai.note, needsAmount: countMissing || ai.gramsPerUnit <= 0)
    }

    static func item(from product: BarcodeProduct) -> DraftItem {
        let serving = product.servingGrams.map { LibraryServing(nameEn: "1 serving", nameAr: "حصة", grams: $0) }
            ?? MealMatcher.gramServing(100)
        let prefix = product.brand.isEmpty ? "" : product.brand + " "
        return DraftItem(nameEn: prefix + product.nameEn, nameAr: prefix + product.nameAr, per100g: product.per100g,
                         servings: [serving, MealMatcher.gramServing(100)], serving: serving, quantity: 1,
                         source: .barcode, note: "Open Food Facts", barcode: product.code)
    }

    static func item(from food: FoodItem) -> DraftItem {
        let serving = LibraryServing(nameEn: food.servingName, nameAr: food.servingName, grams: max(1, food.servingGrams))
        return DraftItem(nameEn: food.nameEn, nameAr: food.nameAr, ref: food.ref,
                         per100g: food.macros * (100 / max(1, food.servingGrams)),
                         servings: [serving, MealMatcher.gramServing(100)], serving: serving, quantity: 1,
                         source: .myFood, barcode: food.barcode)
    }

    /// The owner's foods in matcher form (per 100 g).
    static func matchable(_ food: FoodItem) -> MatchableFood {
        MatchableFood(ref: food.ref, nameEn: food.nameEn, nameAr: food.nameAr,
                      per100g: food.macros * (100 / max(1, food.servingGrams)),
                      servings: [LibraryServing(nameEn: food.servingName, nameAr: food.servingName,
                                                grams: max(1, food.servingGrams))])
    }

    /// Logs every item. Foods the app didn't know become the owner's foods, so next time they match offline.
    @MainActor
    static func log(_ items: [DraftItem], slot: MealSlot, date: Date, model: AppModel) {
        let repo = model.repository
        for item in items where item.grams > 0 {
            let entry: FoodLogEntry
            if let food = model.library.food(ref: item.ref) {
                entry = repo.logLibraryFood(food, serving: item.serving, quantity: item.quantity, slot: slot, date: date)
            } else if let food = repo.customFood(ref: item.ref) ?? existingFood(for: item, repo: repo) {
                entry = repo.logCustomFood(food, quantity: item.grams / max(1, food.servingGrams), slot: slot, date: date)
            } else {
                let food = FoodItem(nameEn: item.nameEn, nameAr: item.nameAr,
                                    servingName: L10n.name(en: item.serving.nameEn, ar: item.serving.nameAr),
                                    servingGrams: item.serving.grams,
                                    macros: (item.per100g * (item.serving.grams / 100)).rounded)
                food.barcode = item.barcode
                model.context.insert(food)
                entry = repo.logCustomFood(food, quantity: item.quantity, slot: slot, date: date)
            }
            entry.aiModel = item.aiModel
        }
        model.didChange()
    }

    @MainActor
    private static func existingFood(for item: DraftItem, repo: NutritionRepository) -> FoodItem? {
        let foods = repo.customFoods()
        if let code = item.barcode, let match = foods.first(where: { $0.barcode == code }) { return match }
        let key = SearchText.normalize(item.nameAr + " " + item.nameEn)
        return foods.first { SearchText.normalize($0.nameAr + " " + $0.nameEn) == key }
    }
}

private extension Macros {
    /// Whole kcal and grams to one decimal, as a label would print them.
    var rounded: Macros {
        Macros(kcal: kcal.rounded(), protein: (protein * 10).rounded() / 10,
               carbs: (carbs * 10).rounded() / 10, fat: (fat * 10).rounded() / 10)
    }
}
