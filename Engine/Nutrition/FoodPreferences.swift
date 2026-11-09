import Foundation

/// Common food allergens (SPEC §16). Tags on bundled foods are best-effort — labels always win.
enum Allergen: String, CaseIterable, Codable, Sendable, Hashable {
    case milk, egg, gluten, peanut, treeNuts, sesame, fish, shellfish, soy
}

/// What the owner likes, avoids and cannot eat (SPEC §16).
struct FoodPreferences: Equatable, Sendable {
    var allergens: Set<Allergen> = []
    /// Food refs never to suggest.
    var disliked: Set<String> = []
    /// Food refs to prefer and pin at the top of logging.
    var favorites: Set<String> = []

    /// Allergens in `food` that the owner avoids.
    func conflicts(_ food: Set<Allergen>) -> Set<Allergen> {
        allergens.intersection(food)
    }

    /// May this be suggested?
    func allowsSuggesting(ref: String, allergens food: Set<Allergen>) -> Bool {
        !disliked.contains(ref) && conflicts(food).isEmpty
    }

    /// Favourites count as fully familiar in suggestion scoring.
    func familiarity(ref: String, base: Double) -> Double {
        favorites.contains(ref) ? 1 : base
    }

    // MARK: Storage as comma-separated text (CloudKit-friendly).

    static func decodeSet(_ text: String) -> Set<String> {
        Set(text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    static func encodeSet(_ set: Set<String>) -> String {
        set.sorted().joined(separator: ",")
    }

    static func decodeAllergens(_ text: String) -> Set<Allergen> {
        Set(decodeSet(text).compactMap(Allergen.init(rawValue:)))
    }

    static func encodeAllergens(_ set: Set<Allergen>) -> String {
        encodeSet(Set(set.map(\.rawValue)))
    }
}

/// One past meal (a day's slot) that can be logged again in one tap.
struct RecentMealKey: Hashable, Sendable {
    var day: Date
    var slot: MealSlot
}

/// Ranks foods for the "quick picks" at the top of logging: favourites, then most used.
enum QuickPicks {
    /// `counts` = how often each ref was logged recently; `lastUsed` = when it was last logged.
    static func rank(counts: [String: Int], lastUsed: [String: Date], favorites: Set<String>, limit: Int = 8) -> [String] {
        let refs = Set(counts.keys).union(favorites)
        return refs.sorted { a, b in
            let fa = favorites.contains(a), fb = favorites.contains(b)
            if fa != fb { return fa }
            let ca = counts[a] ?? 0, cb = counts[b] ?? 0
            if ca != cb { return ca > cb }
            let la = lastUsed[a] ?? .distantPast, lb = lastUsed[b] ?? .distantPast
            if la != lb { return la > lb }
            return a < b
        }
        .prefix(limit)
        .map { $0 }
    }
}
