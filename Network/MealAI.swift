import Foundation

/// What the AI is asked to read.
enum MealAIMode: Sendable {
    /// A description, optionally with a photo of the meal.
    case meal
    /// A photo of a nutrition label.
    case label
}

/// One food the AI found.
struct AIMealItem: Decodable, Sendable, Equatable {
    var nameEn: String
    var nameAr: String
    /// A library id ("chicken-kabsa") or a my-food ref ("custom:…") when one fits.
    var foodId: String?
    var quantity: Double
    var unitEn: String
    var unitAr: String
    var gramsPerUnit: Double
    var per100g: Macros
    var source: String
    var note: String

    enum CodingKeys: String, CodingKey {
        case nameEn = "name_en", nameAr = "name_ar", foodId = "food_id", quantity, unitEn = "unit_en"
        case unitAr = "unit_ar", gramsPerUnit = "grams_per_unit", per100g = "per_100g", source, note
    }
}

struct AIMealResult: Decodable, Sendable, Equatable {
    var items: [AIMealItem]
    var slot: MealSlot?
    /// At most one short question when a food is unclear (amounts are asked by the app).
    var question: String?
    /// Tokens and searches used, filled by the client (not part of the model's answer).
    var usage = AIUsage()

    enum CodingKeys: String, CodingKey {
        case items, slot, question
    }
}

/// A food the owner added, offered to the AI so it reuses the owner's values.
struct AIOwnFood: Sendable {
    var ref: String
    var name: String
    var servingName: String
    var servingGrams: Double
    var per100g: Macros
}

/// Reads a meal with one provider's model (SPEC §18.3). Claude and Gemini get the same instructions,
/// catalogue and answer schema, so their readings can be compared.
protocol MealAI: Sendable {
    var model: AIModel { get }

    func read(text: String, photoJPEG: Data?, mode: MealAIMode, library: FoodLibrary, ownFoods: [AIOwnFood],
              now: Date, languageCode: String) async throws -> AIMealResult
}

extension MealAI {
    func read(text: String, photoJPEG: Data? = nil, mode: MealAIMode = .meal, library: FoodLibrary,
              ownFoods: [AIOwnFood] = [], languageCode: String) async throws -> AIMealResult {
        try await read(text: text, photoJPEG: photoJPEG, mode: mode, library: library, ownFoods: ownFoods,
                       now: .now, languageCode: languageCode)
    }
}

/// The instructions, catalogue and answer schema both providers share.
enum MealPrompt {
    static func instructions(for provider: AIProvider) -> String {
        let answer = switch provider {
        case .anthropic: "Call the record_meal tool exactly once with every item."
        case .gemini: "Answer with one JSON object that follows the response schema and lists every item."
        }
        return """
        You turn what a person ate — described in Arabic or English, or shown in a photo — into log items for a \
        personal nutrition app used in Saudi Arabia. \(answer)

        Values:
        - When a food fits an entry of the catalogue or of "My foods" (same food, even if named differently or in \
        Gulf dialect), set food_id to that id and copy its per-100 g values; the app uses its own verified values.
        - Otherwise set food_id to null and give per-100 g values from reliable data (USDA FoodData Central, the \
        product label, the restaurant's published nutrition). Use web search only for branded or restaurant items \
        you don't know; never for generic foods. Put the source in note, in a few words.
        - Split mixed plates into their main components only when that is clearly more accurate; a known dish \
        (kabsa, mandi, jareesh, mutabbaq, shawarma) stays one item.

        Amounts:
        - Use what was said. Household sizes (small / medium / large plate, cup, piece, loaf, spoon) mean typical \
        Gulf home portions; give quantity, the unit in both languages and grams_per_unit (the weight of ONE unit). \
        For a catalogue food, use one of its servings as the unit when one fits.
        - A weight or volume ("200 g rice", "٣٠٠ مل"): unit "g" / "غ" (or "ml" / "مل"), quantity = the number said, \
        grams_per_unit = 1. Never put the total in grams_per_unit.
        - For a photo, estimate the visible portions.
        - Never guess an amount. When none was said ("eggs", "بيض", "كبسة"), set quantity to 0 and still give \
        the usual unit and its grams_per_unit (e.g. 1 egg = 50 g, medium plate = 350 g); the app asks the person. \
        A singular names one ("بيضة", "an egg" = 1).
        - grams_per_unit is always above 0, also when quantity is 0.
        - question: almost always null. For a common food with variants (milk, bread, rice, coffee) pick the usual \
        Saudi home version and say so in note instead of asking. Ask only when no food can be named at all, \
        one short question in the person's language without gendered verb forms; never about amounts.

        Other fields:
        - name_ar in Arabic, name_en in English, both short.
        - slot only when the person named the meal (breakfast, lunch, dinner, snack); otherwise null.
        - Don't add foods that weren't mentioned or shown. Don't give health advice.
        """
    }

    static let labelInstructions = """
    The photo is a nutrition facts label. Return one item: the product's name if visible, per-100 g values \
    read from the label (convert from per-serving using the printed serving size), source "label", \
    quantity 1, grams_per_unit = the printed serving size in grams (100 if none), unit "serving" / "حصة".
    """

    static func catalogue(_ library: FoodLibrary) -> String {
        var lines = ["Catalogue (id | English | Arabic | per 100 g: kcal, protein g, carbs g, fat g | servings):"]
        for food in library.foods.sorted(by: { $0.id < $1.id }) {
            let m = food.per100g
            let servings = food.servings.map { "\($0.nameEn) = \(Int($0.grams.rounded())) g" }.joined(separator: "; ")
            lines.append("\(food.id) | \(food.nameEn) | \(food.nameAr) | \(fmt(m.kcal)), \(fmt(m.protein)), "
                         + "\(fmt(m.carbs)), \(fmt(m.fat)) | \(servings)")
        }
        return lines.joined(separator: "\n")
    }

    /// The user turn: local time, language, the owner's foods and what was eaten.
    static func request(text: String, mode: MealAIMode, ownFoods: [AIOwnFood], now: Date, languageCode: String) -> String {
        var prompt: [String] = []
        if mode == .label { prompt.append(labelInstructions) }
        let time = now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: "en_GB")))
        prompt.append("Local time: \(time). The person writes in: \(languageCode).")
        if !ownFoods.isEmpty {
            prompt.append("My foods (id | name | serving | per 100 g: kcal, protein, carbs, fat):")
            for food in ownFoods.prefix(60) {
                let m = food.per100g
                prompt.append("\(food.ref) | \(food.name) | \(food.servingName) = \(Int(food.servingGrams.rounded())) g | "
                              + "\(fmt(m.kcal)), \(fmt(m.protein)), \(fmt(m.carbs)), \(fmt(m.fat))")
            }
        }
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt.append(said.isEmpty ? "What was eaten: see the photo." : "What was eaten: \(said)")
        return prompt.joined(separator: "\n")
    }

    private static func fmt(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en")))
    }

    /// The answer's JSON Schema: Claude's strict `record_meal` input and Gemini's response format.
    static let schema: JSONValue = [
        "type": "object",
        "additionalProperties": false,
        "required": ["items", "slot", "question"],
        "properties": [
            "items": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["name_en", "name_ar", "food_id", "quantity", "unit_en", "unit_ar",
                                 "grams_per_unit", "per_100g", "source", "note"],
                    "properties": [
                        "name_en": ["type": "string"],
                        "name_ar": ["type": "string"],
                        "food_id": ["anyOf": [["type": "string"], ["type": "null"]],
                                    "description": "Catalogue id or My foods id when one fits, else null"],
                        "quantity": ["type": "number", "description": "How many units; 0 when no amount was said"],
                        "unit_en": ["type": "string", "description": "One unit, e.g. piece, medium plate, cup, g"],
                        "unit_ar": ["type": "string"],
                        "grams_per_unit": ["type": "number", "description": "Grams of ONE unit (1 for g or ml)"],
                        "per_100g": [
                            "type": "object",
                            "additionalProperties": false,
                            "required": ["kcal", "protein", "carbs", "fat"],
                            "properties": [
                                "kcal": ["type": "number"], "protein": ["type": "number"],
                                "carbs": ["type": "number"], "fat": ["type": "number"],
                            ],
                        ],
                        "source": ["type": "string", "enum": ["catalogue", "estimate", "web", "label"]],
                        "note": ["type": "string", "description": "Where the values come from, a few words"],
                    ],
                ],
            ],
            "slot": ["anyOf": [["type": "string", "enum": ["breakfast", "lunch", "dinner", "snack"]],
                               ["type": "null"]]],
            "question": ["anyOf": [["type": "string"], ["type": "null"]]],
        ],
    ]
}
