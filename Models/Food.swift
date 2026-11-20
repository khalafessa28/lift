import Foundation
import SwiftData

/// Where a log entry came from.
enum LogSource: String, CaseIterable, Codable, Sendable {
    case food, quick, meal, `import`
}

/// Food ids are namespaced so a log entry can point at either catalogue.
enum FoodRef {
    static let libraryPrefix = "lib:"
    static let customPrefix = "custom:"
    static let mealPrefix = "meal:"

    static func library(_ id: String) -> String { libraryPrefix + id }
    static func custom(_ id: String) -> String { customPrefix + id }
    static func meal(_ id: String) -> String { mealPrefix + id }

    static func libraryId(_ ref: String?) -> String? {
        guard let ref, ref.hasPrefix(libraryPrefix) else { return nil }
        return String(ref.dropFirst(libraryPrefix.count))
    }

    static func customId(_ ref: String?) -> String? {
        guard let ref, ref.hasPrefix(customPrefix) else { return nil }
        return String(ref.dropFirst(customPrefix.count))
    }
}

/// A food the user created, e.g. from a nutrition label. Values are per serving.
@Model
final class FoodItem {
    var foodId: String = UUID().uuidString
    var nameEn: String = ""
    var nameAr: String = ""
    var servingName: String = ""
    var servingGrams: Double = 100
    var kcal: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var barcode: String?
    var isArchived: Bool = false
    var createdAt: Date = Date.now

    init(nameEn: String = "", nameAr: String = "", servingName: String = "", servingGrams: Double = 100,
         macros: Macros = .zero) {
        self.nameEn = nameEn
        self.nameAr = nameAr
        self.servingName = servingName
        self.servingGrams = servingGrams
        self.kcal = macros.kcal
        self.protein = macros.protein
        self.carbs = macros.carbs
        self.fat = macros.fat
    }

    var macros: Macros {
        get { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
        set {
            kcal = newValue.kcal
            protein = newValue.protein
            carbs = newValue.carbs
            fat = newValue.fat
        }
    }

    var ref: String { FoodRef.custom(foodId) }
}

/// One thing eaten. Totals are a snapshot taken when it was logged (SPEC §3).
@Model
final class FoodLogEntry {
    var date: Date = Date.now
    var slotRaw: String = MealSlot.snack.rawValue
    var foodId: String?
    var title: String = ""
    var titleAr: String = ""
    var servings: Double = 1
    var servingLabel: String = ""
    var servingLabelAr: String = ""
    var sourceRaw: String = LogSource.food.rawValue
    var kcal: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    /// The AI model that read this item (SPEC §18.3), so readings can be compared over time; nil otherwise.
    var aiModelRaw: String?
    /// What the owner typed or said for this meal (or "photo: …", "barcode: …"), so a wrong reading can be
    /// traced later (SPEC §18.1). Nil for entries logged before 2026-11-17 and for quick adds.
    var inputText: String?
    /// Where the values came from: library, myFood, estimate, web, label or barcode (`DraftSource`).
    var readerRaw: String?
    /// The weight logged, in grams, when known.
    var grams: Double?

    init(date: Date = .now, slot: MealSlot, foodId: String? = nil, title: String, titleAr: String = "",
         servings: Double = 1, servingLabel: String = "", servingLabelAr: String = "",
         source: LogSource, macros: Macros) {
        self.date = date
        self.slotRaw = slot.rawValue
        self.foodId = foodId
        self.title = title
        self.titleAr = titleAr
        self.servings = servings
        self.servingLabel = servingLabel
        self.servingLabelAr = servingLabelAr
        self.sourceRaw = source.rawValue
        self.kcal = macros.kcal
        self.protein = macros.protein
        self.carbs = macros.carbs
        self.fat = macros.fat
    }

    var slot: MealSlot {
        get { MealSlot(rawValue: slotRaw) ?? .snack }
        set { slotRaw = newValue.rawValue }
    }

    var aiModel: AIModel? {
        get { aiModelRaw.flatMap(AIModel.init(rawValue:)) }
        set { aiModelRaw = newValue?.rawValue }
    }

    var source: LogSource {
        get { LogSource(rawValue: sourceRaw) ?? .food }
        set { sourceRaw = newValue.rawValue }
    }

    var macros: Macros {
        get { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
        set {
            kcal = newValue.kcal
            protein = newValue.protein
            carbs = newValue.carbs
            fat = newValue.fat
        }
    }

    /// Change the amount eaten, scaling the snapshot proportionally.
    func rescale(to newServings: Double) {
        guard servings > 0, newServings > 0 else { return }
        macros = macros * (newServings / servings)
        servings = newServings
    }
}

/// A saved combination of foods the user eats often.
@Model
final class MealTemplate {
    var mealId: String = UUID().uuidString
    var name: String = ""
    var slotRaw: String?
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .cascade, inverse: \MealTemplateItem.meal)
    var items: [MealTemplateItem]? = []

    init(name: String, slot: MealSlot? = nil) {
        self.name = name
        self.slotRaw = slot?.rawValue
    }

    var slot: MealSlot? {
        get { slotRaw.flatMap(MealSlot.init(rawValue:)) }
        set { slotRaw = newValue?.rawValue }
    }

    var sortedItems: [MealTemplateItem] {
        (items ?? []).sorted { $0.order < $1.order }
    }

    var totals: Macros { (items ?? []).map(\.macros).sum() }

    var ref: String { FoodRef.meal(mealId) }
}

@Model
final class MealTemplateItem {
    var order: Int = 0
    var foodId: String?
    var title: String = ""
    var titleAr: String = ""
    var servings: Double = 1
    var servingLabel: String = ""
    var servingLabelAr: String = ""
    var kcal: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var meal: MealTemplate?

    init(order: Int, foodId: String?, title: String, titleAr: String, servings: Double,
         servingLabel: String, servingLabelAr: String, macros: Macros) {
        self.order = order
        self.foodId = foodId
        self.title = title
        self.titleAr = titleAr
        self.servings = servings
        self.servingLabel = servingLabel
        self.servingLabelAr = servingLabelAr
        self.kcal = macros.kcal
        self.protein = macros.protein
        self.carbs = macros.carbs
        self.fat = macros.fat
    }

    var macros: Macros { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
}
