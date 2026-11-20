import Foundation

/// A food the matcher can pick: from the library or the owner's own foods.
struct MatchableFood: Sendable, Identifiable, Equatable {
    var ref: String
    var nameEn: String
    var nameAr: String
    var per100g: Macros
    var servings: [LibraryServing]
    var approximate = false
    var allergens: Set<Allergen> = []
    /// Other names people use, matched like the name itself.
    var aliases: [String] = []

    var id: String { ref }
    var defaultServing: LibraryServing {
        servings.first ?? LibraryServing(nameEn: "100 g", nameAr: "100 غ", grams: 100)
    }
}

extension LibraryFood {
    var matchable: MatchableFood {
        MatchableFood(ref: ref, nameEn: nameEn, nameAr: nameAr, per100g: per100g, servings: servings,
                      approximate: approximate, allergens: allergenSet, aliases: aliases ?? [])
    }
}

/// One food of a described meal, matched to a candidate and portioned (SPEC §18.2).
struct MatchedItem: Sendable {
    var phrase: MealPhrase
    /// The food words as said, for display and for the AI when nothing matched.
    var text: String
    var food: MatchableFood?
    var serving: LibraryServing
    var quantity: Double
    /// Nothing about the amount was said; a default serving is used.
    var amountAssumed: Bool
    var alternatives: [MatchableFood]

    var grams: Double { serving.grams * quantity }
    var macros: Macros? { food.map { $0.per100g * (grams / 100) } }
}

struct MealMatch: Sendable {
    var items: [MatchedItem]
    var slot: MealSlot?

    /// Every item was found locally — no need to go online.
    var isComplete: Bool { !items.isEmpty && items.allSatisfy { $0.food != nil } }
    var unmatched: [MatchedItem] { items.filter { $0.food == nil } }
}

/// Matches described foods against the library and the owner's foods, offline (SPEC §18.2).
struct MealMatcher: Sendable {
    let candidates: [MatchableFood]
    private let boosts: [String: Double]
    private let tokenSets: [String: Set<String>]
    private let mainNames: [String: [[String]]]
    /// Words that start some food's name — food nouns, as opposed to descriptors like "white" or "cooked".
    private let headWords: Set<String>
    /// Per food, the English words before the first comma ("Rice cakes" → rice, cakes): nouns, not descriptors.
    private let coreWords: [String: Set<String>]
    private let vocabulary: Set<String>

    /// Gulf and spelling variants mapped to the library's words.
    static let synonyms: [String: String] = ["رز": "ارز", "شاهي": "شاي", "بيضات": "بيض", "eggs": "egg"]

    /// A word counts as minimum share of a query when this much of it matches.
    static let minimumCoverage = 0.6

    /// `boosts`: a small preference (0…1) for foods the owner logs often.
    init(candidates: [MatchableFood], boosts: [String: Double] = [:]) {
        self.candidates = candidates
        self.boosts = boosts
        var sets: [String: Set<String>] = [:]
        var names: [String: [[String]]] = [:]
        var cores: [String: Set<String>] = [:]
        var vocab = Set(Self.synonyms.keys)
        for food in candidates {
            var set = Set<String>()
            let idWords = food.ref.split(separator: ":").last.map { $0.replacingOccurrences(of: "-", with: " ") } ?? ""
            for text in [food.nameAr, food.nameEn, idWords] + food.aliases
                + food.servings.flatMap({ [$0.nameAr, $0.nameEn] }) {
                for token in MealTextParser.tokens(text) where Double(token) == nil {
                    // "وزيت" in "بيضتان وزيت قليل" is "and oil": as a known word it would stop
                    // "لبنة وزيت زيتون" from splitting before the oil.
                    if !Self.isAndPrefixed(token) { vocab.insert(token) }
                    set.formUnion(Self.variants(token))
                }
            }
            sets[food.ref] = set
            let coreEn = food.nameEn.split(whereSeparator: { ",(".contains($0) }).first.map(String.init) ?? ""
            cores[food.ref] = Set(MealTextParser.tokens(coreEn).map { Self.synonyms[$0] ?? $0 })
            // Arabic name, English name, then the aliases (each one a name of its own).
            names[food.ref] = ([food.nameAr, food.nameEn] + food.aliases).map { name in
                let main = name.split(separator: "(").first.map(String.init) ?? name
                return MealTextParser.tokens(main).filter { Double($0) == nil }.map { token in
                    let plain = token.hasPrefix("و") && token.count >= 4
                        ? MealTextParser.stripArticle(String(token.dropFirst())) : token
                    return Self.synonyms[plain] ?? plain
                }
            }
        }
        tokenSets = sets
        mainNames = names
        coreWords = cores
        // Arabic names start with the food ("أرز أبيض"); English ones may not ("White toast"), so English
        // nouns come from `coreWords` instead.
        headWords = Set(names.values.compactMap { $0.first?.first })
        vocabulary = vocab.union(sets.values.joined().filter { !Self.isAndPrefixed($0) })
    }

    /// A word glued to "و" ("ودجاج"), not a word that starts with it ("ورق", "وسط").
    private static func isAndPrefixed(_ token: String) -> Bool {
        token.hasPrefix("و") && token.count >= 4
    }

    init(library: FoodLibrary, extra: [MatchableFood] = [], boosts: [String: Double] = [:]) {
        self.init(candidates: extra + library.foods.map(\.matchable), boosts: boosts)
    }

    private static func variants(_ token: String) -> Set<String> {
        var out: Set<String> = [token, synonyms[token] ?? token]
        if token.hasPrefix("و"), token.count >= 4 {
            let rest = MealTextParser.stripArticle(String(token.dropFirst()))
            out.insert(rest)
            out.insert(synonyms[rest] ?? rest)
        }
        return out
    }

    private static let suffixes = ["ات", "ين", "ون", "ه", "ي", "es", "s"]

    /// The word and its forms without one plural or feminine ending ("تمرات" → "تمر", "dates" → "date", "dat").
    static func stems(_ word: String) -> Set<String> {
        var out: Set<String> = [word]
        for suffix in suffixes where word.hasSuffix(suffix) && word.count - suffix.count >= 2 {
            out.insert(String(word.dropLast(suffix.count)))
        }
        return out
    }

    /// Same word, or the same stem once a plural or feminine ending is removed.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) >= 3 else { return false }
        return !stems(a).isDisjoint(with: stems(b))
    }

    // MARK: Matching

    func match(_ text: String) -> MealMatch {
        let isKnown: (String) -> Bool = { vocabulary.contains($0) }
        var items: [MatchedItem] = []
        for segment in MealTextParser.segments(text) {
            let words = MealTextParser.tokens(segment)
            let groups = MealTextParser.splitConjunctions(words, isKnown: isKnown)
            // A dish named with "و" ("رز ودجاج") stays one item when one food covers every word.
            if groups.count > 1 {
                let whole = MealTextParser.phrase(groups.flatMap { $0 }, isKnown: isKnown)
                if let best = rank(whole).first, best.coverage >= 0.99, best.nameShare >= 0.5 {
                    items.append(item(for: whole, ranked: rank(whole)))
                    continue
                }
            }
            for group in groups {
                let phrase = MealTextParser.phrase(group, isKnown: isKnown)
                guard !phrase.foodWords.isEmpty else { continue }
                items.append(item(for: phrase, ranked: rank(phrase)))
            }
        }
        return MealMatch(items: items, slot: MealTextParser.slot(in: text))
    }

    struct Ranked {
        var food: MatchableFood
        var coverage: Double
        var nameShare: Double
        var score: Double
    }

    /// Candidates whose names cover most of the food words, best first.
    func rank(_ phrase: MealPhrase, limit: Int = 4) -> [Ranked] {
        let query = phrase.foodWords.map { Self.synonyms[$0] ?? $0 }
        guard !query.isEmpty else { return [] }
        var ranked: [(Ranked, Int)] = []
        for (index, food) in candidates.enumerated() {
            guard let tokens = tokenSets[food.ref] else { continue }
            var covered = 0.0
            for word in query {
                if tokens.contains(word) { covered += 1 }
                else if tokens.contains(where: { Self.similar($0, word) }) { covered += 0.8 }
            }
            let coverage = covered / Double(query.count)
            guard coverage >= Self.minimumCoverage else { continue }
            // Share of the name that was said; unsaid food words ("chicken" in "rice with chicken")
            // weigh more than unsaid descriptors ("white", "cooked").
            // Unsaid descriptors count once however many there are: "Milk, full fat" and "Milk, skim"
            // are equally plain "milk", and the list's order (most usual first) decides.
            let core = coreWords[food.ref] ?? []
            let nameShare = (mainNames[food.ref] ?? []).enumerated().map { language, name -> Double in
                let nouns = language == 1 ? core : headWords
                var hit = 0.0
                var missedNouns = 0.0
                var missedDescriptor = false
                for token in name {
                    if query.contains(where: { Self.similar($0, token) }) { hit += 1 }
                    else if nouns.contains(token) { missedNouns += 1.5 }
                    else { missedDescriptor = true }
                }
                let missed = missedNouns + (missedDescriptor ? 0.5 : 0)
                return hit > 0 ? hit / (hit + missed) : 0
            }.max() ?? 0
            let servingNamed = food.servings.contains { servingNamedIn(phrase, $0) } ? 2.0 : 0
            // A household unit said ("شريحة", "can") favours foods that come in it: a slice is never half a cup.
            let unitFits = phrase.unit.map { unit in
                unit.gramsPerUnit == nil && food.servings.contains { Self.serving($0, isIn: unit) } ? 2.0 : 0
            } ?? 0
            // The name's head word is the food itself: "أرز أبيض" is rice, "كعك الأرز" is a cake.
            let head = (mainNames[food.ref] ?? []).contains { name in
                name.first.map { Self.similar($0, query[0]) } ?? false
            } ? 2.0 : 0
            let score = coverage * 10 + nameShare * 3 + servingNamed + unitFits + head + (boosts[food.ref] ?? 0)
            ranked.append((Ranked(food: food, coverage: coverage, nameShare: nameShare, score: score), index))
        }
        // Ties keep the list's order, so the same words always give the same food.
        ranked.sort { $0.0.score != $1.0.score ? $0.0.score > $1.0.score : $0.1 < $1.1 }
        return ranked.prefix(limit).map(\.0)
    }

    private func item(for phrase: MealPhrase, ranked: [Ranked]) -> MatchedItem {
        let text = phrase.foodWords.joined(separator: " ")
        guard let best = ranked.first else {
            let grams = phrase.grams
            return MatchedItem(phrase: phrase, text: text, food: nil,
                               serving: Self.gramServing(grams ?? 100), quantity: 1,
                               amountAssumed: phrase.amountIsMissing, alternatives: [])
        }
        let portion = Self.portion(for: best.food, phrase: phrase)
        return MatchedItem(phrase: phrase, text: text, food: best.food, serving: portion.serving,
                           quantity: portion.quantity, amountAssumed: portion.assumed,
                           alternatives: ranked.dropFirst().map(\.food))
    }

    // MARK: Portions

    private static let fractionWords: Set<String> = ["ربع", "نص", "نصف", "ثلث", "half", "quarter"]

    /// The serving named in the phrase ("ربع دجاجة", "بيضة"), compared word by word.
    private func servingNamedIn(_ phrase: MealPhrase, _ serving: LibraryServing) -> Bool {
        Self.servingNamed(in: phrase, serving)
    }

    private static func servingNamed(in phrase: MealPhrase, _ serving: LibraryServing) -> Bool {
        for name in [serving.nameAr, serving.nameEn] {
            let words = MealTextParser.tokens(name).filter { Double($0) == nil }
            guard !words.isEmpty else { continue }
            if words.allSatisfy({ word in phrase.tokens.contains { similar($0, word) } }) { return true }
        }
        return false
    }

    /// The serving is measured in this unit ("1 slice" for `.slice`).
    static func serving(_ serving: LibraryServing, isIn unit: PortionUnit) -> Bool {
        let words = Set((MealTextParser.tokens(serving.nameAr) + MealTextParser.tokens(serving.nameEn))
            .filter { Double($0) == nil })
        return unit.servingWords.contains { entry in entry.split(separator: " ").allSatisfy { words.contains(String($0)) } }
    }

    static func gramServing(_ grams: Double) -> LibraryServing {
        let text = Int(grams.rounded()).formatted(.number.locale(Locale(identifier: "en")))
        return LibraryServing(nameEn: "\(text) g", nameAr: "\(text) غ", grams: grams)
    }

    /// How many units a serving holds: "3 dates" → 3, "1 cup" → 1.
    static func unitCount(_ serving: LibraryServing) -> Double {
        if let first = serving.nameEn.split(separator: " ").first, let n = Double(first), n > 0 { return n }
        return 1
    }

    /// Picks the serving and quantity for what was said (SPEC §18.2).
    static func portion(for food: MatchableFood, phrase: MealPhrase)
        -> (serving: LibraryServing, quantity: Double, assumed: Bool) {
        if let grams = phrase.grams { return (gramServing(grams), 1, false) }

        guard let chosen = bestServing(for: food, phrase: phrase) else {
            return (food.defaultServing, phrase.quantity ?? 1, phrase.amountIsMissing || phrase.unit != nil)
        }
        var quantity = phrase.quantity ?? 1
        // "ربع دجاجة": the fraction is part of the serving's name, not a multiplier.
        let servingWords = MealTextParser.tokens(chosen.nameAr) + MealTextParser.tokens(chosen.nameEn)
        if servingWords.contains(where: { fractionWords.contains($0) && phrase.tokens.contains($0) }) {
            quantity = 1
        }
        let count = unitCount(chosen)
        if count > 1, phrase.quantity != nil {
            return (gramServing(chosen.grams / count * quantity), 1, false)
        }
        return (chosen, quantity, phrase.amountIsMissing && !namesOne(chosen, in: phrase))
    }

    /// The food's serving that the unit, size or name in the phrase points to; nil when none does.
    /// `named`: only a serving the phrase actually names (not a medium one picked by default).
    static func bestServing(for food: MatchableFood, phrase: MealPhrase, named: Bool = false) -> LibraryServing? {
        var best: (serving: LibraryServing, score: Double)?
        for serving in food.servings {
            let words = Set((MealTextParser.tokens(serving.nameAr) + MealTextParser.tokens(serving.nameEn))
                .filter { Double($0) == nil })
            func has(_ list: [String]) -> Bool {
                list.contains { entry in entry.split(separator: " ").allSatisfy { words.contains(String($0)) } }
            }
            var score = 0.0
            if let unit = phrase.unit, has(unit.servingWords) { score += 2 }
            if let size = phrase.size {
                if has(size.servingWords) { score += 1.5 }
                else if PortionSize.allCases.contains(where: { $0 != size && has($0.servingWords) }) { score -= 1 }
            } else if has(PortionSize.medium.servingWords) {
                score += 0.3
            }
            if servingNamed(in: phrase, serving) { score += 2 }
            if unitCount(serving) > 1, phrase.quantity != nil { score -= 0.5 }
            if best == nil || score > best!.score { best = (serving, score) }
        }
        guard let best, best.score >= (named ? 1 : 0.01) else { return nil }
        return best.serving
    }

    /// The unit's singular said on its own: "بيضة" and "egg" are one, "بيض" and "eggs" are no amount.
    private static func namesOne(_ serving: LibraryServing, in phrase: MealPhrase) -> Bool {
        let words = (MealTextParser.tokens(serving.nameAr) + MealTextParser.tokens(serving.nameEn))
            .filter { Double($0) == nil && $0.count >= 3 }
        return words.contains { phrase.tokens.contains($0) }
    }
}
