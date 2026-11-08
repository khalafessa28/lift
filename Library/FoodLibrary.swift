import Foundation

enum FoodCategory: String, CaseIterable, Codable, Sendable {
    case protein, dairy, supplements, grains, bread, legumes, vegetables
    case fruit, nuts, fats, dishes, fastfood, sweets, beverages
}

struct LibraryServing: Codable, Hashable, Sendable {
    var nameEn: String
    var nameAr: String
    var grams: Double
}

/// A bundled, read-only food. Values are per 100 g (SPEC §10.2).
struct LibraryFood: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var category: FoodCategory
    var nameEn: String
    var nameAr: String
    var per100g: Macros
    var servings: [LibraryServing]
    var slots: [MealSlot]?
    var suggest: Bool
    var approximate: Bool
    var source: String

    var ref: String { FoodRef.library(id) }

    var defaultServing: LibraryServing {
        servings.first ?? LibraryServing(nameEn: "100 g", nameAr: "100 غ", grams: 100)
    }

    func macros(grams: Double) -> Macros {
        per100g * (grams / 100)
    }
}

/// The bundled food catalogue with Arabic/English search.
struct FoodLibrary: Sendable {
    let foods: [LibraryFood]
    private let byId: [String: LibraryFood]
    private let searchKeys: [String: String]

    init(foods: [LibraryFood]) {
        self.foods = foods
        self.byId = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.searchKeys = Dictionary(
            foods.map { ($0.id, SearchText.normalize("\($0.nameEn) \($0.nameAr) \($0.id)")) },
            uniquingKeysWith: { first, _ in first })
    }

    static let empty = FoodLibrary(foods: [])

    private struct File: Decodable {
        var version: Int
        var foods: [LibraryFood]
    }

    static func load(from data: Data) throws -> FoodLibrary {
        FoodLibrary(foods: try JSONDecoder().decode(File.self, from: data).foods)
    }

    static func loadBundled(bundle: Bundle = .main) throws -> FoodLibrary {
        guard let url = bundle.url(forResource: "foods", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try load(from: Data(contentsOf: url))
    }

    func food(id: String) -> LibraryFood? { byId[id] }

    func food(ref: String?) -> LibraryFood? { FoodRef.libraryId(ref).flatMap { byId[$0] } }

    /// Every word of the query must appear; names that start with the query rank first.
    func search(_ query: String, limit: Int = 50) -> [LibraryFood] {
        let q = SearchText.normalize(query)
        let words = q.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return Array(foods.prefix(limit)) }

        let firstWord = words[0]

        func rank(_ food: LibraryFood) -> Int? {
            guard let key = searchKeys[food.id] else { return nil }
            for word in words where !key.contains(word) { return nil }
            let names: [String] = [SearchText.normalize(food.nameEn), SearchText.normalize(food.nameAr)]
            for name in names where name.hasPrefix(q) { return 0 }
            for name in names {
                for part in name.split(separator: " ") where part.hasPrefix(firstWord) { return 1 }
            }
            return 2
        }

        var ranked: [(food: LibraryFood, rank: Int)] = []
        for food in foods {
            if let r = rank(food) { ranked.append((food, r)) }
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.food.nameEn < b.food.nameEn
        }
        return ranked.prefix(limit).map { $0.food }
    }
}

/// Search normalization: case and diacritics ignored; Arabic letter variants unified (SPEC §10.2).
enum SearchText {
    private static let arabicMap: [Character: Character] = [
        "أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا",
        "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي",
    ]

    static func normalize(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.value {
            case 0x064B...0x065F, 0x0670, 0x0640:   // harakat, superscript alef, tatweel
                continue
            default:
                let ch = Character(scalar)
                out.append(arabicMap[ch] ?? ch)
            }
        }
        let folded = out.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        let cleaned = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }
}
