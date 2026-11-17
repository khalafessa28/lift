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
    /// What the owner typed or said (or "photo: …" / "barcode: …"), kept on the logged entry.
    var inputText: String?

    var grams: Double { serving.grams * quantity }
    var macros: Macros { per100g * (grams / 100) }

    /// Values from an estimate, a label or a barcode that look wrong; list foods are trusted (SPEC §18.3).
    var issues: [ValueIssue] {
        switch source {
        case .library, .myFood: []
        case .estimate, .web, .label, .barcode: ValuePlausibility.issues(per100g: per100g, grams: needsAmount ? 0 : grams)
        }
    }

    /// The owner typed the weight: the item is that many grams, counted from now on.
    mutating func setGrams(_ grams: Double) {
        guard grams > 0 else { return }
        serving = MealMatcher.gramServing(grams)
        quantity = 1
        needsAmount = false
    }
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
        // 0 means the amount wasn't said: the owner enters it (never a guess, never a quarter portion).
        let countMissing = ai.quantity <= 0
        let known = ai.foodId.flatMap { id in
            library.food(id: FoodRef.libraryId(id) ?? id)?.matchable ?? ownFoods.first { $0.ref == id }
        }
        let portion = portion(for: ai, food: known)
        if let food = known {
            var servings = food.servings
            if !servings.contains(portion.serving) { servings.insert(portion.serving, at: 0) }
            return DraftItem(nameEn: food.nameEn, nameAr: food.nameAr, ref: food.ref, per100g: food.per100g,
                             servings: servings, serving: portion.serving, quantity: portion.quantity,
                             source: food.ref.hasPrefix(FoodRef.customPrefix) ? .myFood : .library,
                             needsAmount: countMissing, allergens: food.allergens)
        }
        var per100g = ai.per100g
        if per100g.kcal <= 0 { per100g.kcal = per100g.kcalFromMacros.rounded() }
        let source: DraftSource = switch ai.source {
        case "web": .web
        case "label": .label
        default: .estimate
        }
        var servings = [portion.serving]
        if portion.serving.grams != 100 { servings.append(MealMatcher.gramServing(100)) }
        return DraftItem(nameEn: ai.nameEn, nameAr: ai.nameAr, per100g: per100g,
                         servings: servings, serving: portion.serving, quantity: portion.quantity,
                         source: source, note: ai.note, needsAmount: countMissing || portion.unknownUnit)
    }

    /// The serving and count for an AI item.
    /// - A weight or volume ("g", "ml", "kg") is the amount itself: 200 g is 200 g, never 200 × 200 g.
    /// - A list food uses its own serving when the AI's unit names one ("medium plate", "egg"), so the
    ///   grams are the verified ones; otherwise the AI's unit weight.
    /// - An unknown unit weight becomes 100 g and the owner is asked.
    static func portion(for ai: AIMealItem, food: MatchableFood?)
        -> (serving: LibraryServing, quantity: Double, unknownUnit: Bool) {
        let said = ai.quantity > 0 ? ai.quantity : nil
        let unitPhrase = MealTextParser.phrase(
            MealTextParser.tokens(ai.unitEn) + MealTextParser.tokens(ai.unitAr), isKnown: { _ in false })
        if let perUnit = unitPhrase.unit?.gramsPerUnit {
            guard let said else {
                return (food?.defaultServing ?? MealMatcher.gramServing(100), 1, false)
            }
            // "quantity 200, unit g" is 200 g whatever grams_per_unit says; "1 g" with grams_per_unit 200 is 200 g.
            let byCount = said * perUnit * (unitPhrase.quantity ?? 1)
            let grams = said <= 1 && ai.gramsPerUnit > perUnit ? said * ai.gramsPerUnit : byCount
            return (MealMatcher.gramServing(grams), 1, false)
        }
        if let food {
            var phrase = unitPhrase
            phrase.quantity = 1              // a single unit: "1 egg" rather than "2 eggs"
            if let serving = MealMatcher.bestServing(for: food, phrase: phrase, named: true) {
                let count = MealMatcher.unitCount(serving)
                let unit = count > 1 ? MealMatcher.gramServing(serving.grams / count) : serving
                return (unit, said ?? 1, false)
            }
            if ai.gramsPerUnit <= 0 { return (food.defaultServing, said ?? 1, false) }
        }
        guard ai.gramsPerUnit > 0 else { return (MealMatcher.gramServing(100), 1, true) }
        let serving = LibraryServing(nameEn: ai.unitEn, nameAr: ai.unitAr, grams: ai.gramsPerUnit)
        return (serving, said ?? 1, false)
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
            entry.inputText = item.inputText
            entry.readerRaw = item.source.rawValue
            entry.grams = (item.grams * 10).rounded() / 10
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
