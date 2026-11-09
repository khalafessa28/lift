import Foundation

/// The Claude models the owner can pick in Settings (SPEC §18.3).
enum AIModel: String, CaseIterable, Sendable {
    case opus = "claude-opus-5-5"
    case haiku = "claude-haiku-5-5"
}

/// What the AI is asked to read.
enum MealAIMode: Sendable {
    /// A description, optionally with a photo of the meal.
    case meal
    /// A photo of a nutrition label.
    case label
}

/// One food the AI found, as returned by the `record_meal` tool.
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
    /// At most one short question when an amount couldn't be inferred.
    var question: String?
}

/// Builds the meal request and reads the answer (SPEC §18.3).
struct MealAI: Sendable {
    var client: AnthropicClient
    var model: AIModel = .opus
    var webSearch = true

    struct OwnFood: Sendable {
        var ref: String
        var name: String
        var servingName: String
        var servingGrams: Double
        var per100g: Macros
    }

    func read(text: String, photoJPEG: Data? = nil, mode: MealAIMode = .meal, library: FoodLibrary,
              ownFoods: [OwnFood] = [], now: Date = .now, languageCode: String) async throws -> AIMealResult {
        let body = Self.body(model: model, webSearch: webSearch, text: text, photoJPEG: photoJPEG, mode: mode,
                             library: library, ownFoods: ownFoods, now: now, languageCode: languageCode)
        let betas = model == .opus ? ["server-side-fallback-2026-07-01"] : []
        var request = body
        // Server tools (web search) may pause a long turn; send it back to continue (max three times).
        for _ in 0..<3 {
            let response = try await client.send(request, betas: betas)
            switch response["stop_reason"]?.string {
            case "refusal":
                throw AIError.refusal
            case "pause_turn":
                guard case .object(var object) = request, case .array(var messages)? = object["messages"],
                      let content = response["content"] else { throw AIError.badResponse }
                messages.append(["role": "assistant", "content": content])
                object["messages"] = .array(messages)
                request = .object(object)
                continue
            default:
                return try Self.result(from: response)
            }
        }
        throw AIError.noResult
    }

    /// The `record_meal` input from a response.
    static func result(from response: JSONValue) throws -> AIMealResult {
        for block in response["content"]?.array ?? [] {
            if block["type"]?.string == "tool_use", block["name"]?.string == "record_meal", let input = block["input"] {
                guard let result = try? input.decode(AIMealResult.self) else { throw AIError.badResponse }
                return result
            }
        }
        throw AIError.noResult
    }

    // MARK: Request

    static let instructions = """
    You turn what a person ate — described in Arabic or English, or shown in a photo — into log items for a \
    personal nutrition app used in Saudi Arabia. Call the record_meal tool exactly once with every item.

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
    Gulf home portions; give quantity, the unit in both languages and grams_per_unit.
    - For a photo, estimate the visible portions.
    - If an amount can't be inferred at all, still give a typical portion and ask one short question in the \
    person's language in `question`; otherwise question is null. Questions must not use gendered verb forms.

    Other fields:
    - name_ar in Arabic, name_en in English, both short.
    - slot only when the person named the meal (breakfast, lunch, dinner, snack); otherwise null.
    - Don't add foods that weren't mentioned or shown. Don't give health advice.
    """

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

    private static func fmt(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en")))
    }

    static let recordMealTool: JSONValue = [
        "name": "record_meal",
        "description": "Record every food of the person's meal with its amount and per-100 g values.",
        "strict": true,
        "input_schema": [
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
                            "quantity": ["type": "number", "description": "How many units"],
                            "unit_en": ["type": "string", "description": "One unit, e.g. piece, medium plate, cup, g"],
                            "unit_ar": ["type": "string"],
                            "grams_per_unit": ["type": "number"],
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
        ],
    ]

    static func body(model: AIModel, webSearch: Bool, text: String, photoJPEG: Data?, mode: MealAIMode,
                     library: FoodLibrary, ownFoods: [OwnFood], now: Date, languageCode: String) -> JSONValue {
        var tools: [JSONValue] = []
        if webSearch {
            let type = model == .opus ? "web_search_20260209" : "web_search_20250305"
            tools.append(["type": .string(type), "name": "web_search", "max_uses": 3])
        }
        tools.append(recordMealTool)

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

        var content: [JSONValue] = []
        if let photoJPEG {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg",
                                       "data": .string(photoJPEG.base64EncodedString())]])
        }
        content.append(["type": "text", "text": .string(prompt.joined(separator: "\n"))])

        var body: [String: JSONValue] = [
            "model": .string(model.rawValue),
            "max_tokens": 16000,
            "output_config": ["effort": "medium"],
            "system": [
                ["type": "text", "text": .string(instructions)],
                ["type": "text", "text": .string(catalogue(library)), "cache_control": ["type": "ephemeral"]],
            ],
            "tools": .array(tools),
            "tool_choice": ["type": "auto"],
            "messages": [["role": "user", "content": .array(content)]],
        ]
        // On a safety decline Claude Opus 5.5 re-runs the request on Anthropic's recommended model.
        if model == .opus { body["fallbacks"] = "default" }
        return .object(body)
    }
}
