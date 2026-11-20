import Foundation

/// A unit a portion can be said in (SPEC §18.2).
enum PortionUnit: String, CaseIterable, Sendable {
    case gram, kilogram, millilitre, litre
    case cup, tablespoon, teaspoon, piece, slice, plate, bowl, can, loaf, sandwich, handful, scoop, bottle

    /// Grams per unit for weights and volumes (1 ml ≈ 1 g); nil for household units.
    var gramsPerUnit: Double? {
        switch self {
        case .gram, .millilitre: 1
        case .kilogram, .litre: 1000
        default: nil
        }
    }

    /// Normalized words that name this unit in library serving names (English and Arabic).
    var servingWords: [String] {
        switch self {
        case .gram, .kilogram, .millilitre, .litre: []
        case .cup: ["cup", "glass", "mug", "finjan", "كوب", "كاس", "فنجان"]
        case .tablespoon: ["tbsp", "spoon", "ملعقه"]
        case .teaspoon: ["tsp", "ملعقه صغيره"]
        case .piece: ["piece", "pieces", "حبه", "قطعه", "قطع", "حبات"]
        case .slice: ["slice", "slices", "شريحه", "شرائح"]
        case .plate: ["plate", "صحن", "طبق"]
        case .bowl: ["bowl", "زبديه", "صحن شوربه"]
        case .can: ["can", "علبه"]
        case .loaf: ["loaf", "رغيف"]
        case .sandwich: ["sandwich", "سندويشه", "سندويش"]
        case .handful: ["handful", "حفنه"]
        case .scoop: ["scoop", "سكوب"]
        case .bottle: ["bottle", "قاروره", "علبه"]
        }
    }
}

enum PortionSize: String, CaseIterable, Sendable {
    case small, medium, large

    /// Normalized words for this size in library serving names.
    var servingWords: [String] {
        switch self {
        case .small: ["small", "صغير", "صغيره"]
        case .medium: ["medium", "وسط", "متوسط", "متوسطه"]
        case .large: ["large", "كبير", "كبيره"]
        }
    }
}

/// One food as the owner said it: "صحن كبسة وسط", "2 eggs", "200 g rice".
struct MealPhrase: Equatable, Sendable {
    /// The food words, normalized, without amounts, units, sizes or filler.
    var foodWords: [String]
    /// Every normalized token of the phrase (used to pick a serving such as "ربع دجاجة").
    var tokens: [String]
    var quantity: Double?
    var unit: PortionUnit?
    var size: PortionSize?

    /// A weight or volume said outright ("200 g", "half a litre").
    var grams: Double? {
        guard let perUnit = unit?.gramsPerUnit else { return nil }
        return (quantity ?? 1) * perUnit
    }

    /// True when nothing about the amount was said.
    var amountIsMissing: Bool { quantity == nil && unit == nil && size == nil }
}

/// Free text → foods with amounts, in Arabic or English, offline (SPEC §18.2).
enum MealTextParser {
    // MARK: Vocabulary (normalized with SearchText)

    private static let numberWords: [String: Double] = [
        "واحد": 1, "واحده": 1, "وحده": 1, "اثنين": 2, "اثنان": 2, "اتنين": 2, "ثنتين": 2, "اثنتين": 2,
        "ثلاث": 3, "ثلاثه": 3, "اربع": 4, "اربعه": 4, "خمس": 5, "خمسه": 5, "ست": 6, "سته": 6,
        "سبع": 7, "سبعه": 7, "ثمان": 8, "ثماني": 8, "ثمانيه": 8, "تسع": 9, "تسعه": 9, "عشر": 10, "عشره": 10,
        "نص": 0.5, "نصف": 0.5, "ربع": 0.25, "ثلث": 1.0 / 3,
        "one": 1, "a": 1, "an": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "half": 0.5, "quarter": 0.25, "couple": 2,
    ]

    /// "ونص" after an amount: "صحن ونص" = 1.5 plates.
    private static let andFractions: [String: Double] = ["ونص": 0.5, "ونصف": 0.5, "وربع": 0.25]

    private static let unitWords: [String: PortionUnit] = {
        var map: [String: PortionUnit] = [:]
        let table: [(PortionUnit, [String])] = [
            (.gram, ["غ", "غم", "غرام", "غرامات", "جرام", "جرامات", "جم", "g", "gr", "gram", "grams", "grm"]),
            (.kilogram, ["كيلو", "كغ", "كجم", "kg", "kilo", "kilos"]),
            (.millilitre, ["مل", "ملي", "ml", "millilitre", "milliliter"]),
            (.litre, ["لتر", "ليتر", "l", "litre", "liter", "litres", "liters"]),
            (.cup, ["كوب", "اكواب", "كاس", "كاسه", "فنجان", "فناجين", "cup", "cups", "glass", "glasses", "mug"]),
            (.tablespoon, ["ملعقه", "ملاعق", "معلقه", "tbsp", "tablespoon", "tablespoons", "spoon", "spoons"]),
            (.teaspoon, ["tsp", "teaspoon", "teaspoons"]),
            (.piece, ["حبه", "حبات", "قطعه", "قطع", "piece", "pieces", "pc", "pcs"]),
            (.slice, ["شريحه", "شرائح", "slice", "slices"]),
            (.plate, ["صحن", "صحون", "طبق", "اطباق", "plate", "plates", "dish"]),
            (.bowl, ["زبديه", "سلطانيه", "bowl", "bowls"]),
            (.can, ["علبه", "علب", "can", "cans", "tin", "pack"]),
            (.loaf, ["رغيف", "ارغفه", "loaf", "loaves"]),
            (.sandwich, ["سندويش", "سندويشه", "ساندويش", "ساندويتش", "ساندويشه", "سندوتش", "sandwich", "sandwiches"]),
            (.handful, ["حفنه", "قبضه", "handful"]),
            (.scoop, ["سكوب", "scoop", "scoops"]),
            (.bottle, ["قاروره", "bottle", "bottles"]),
        ]
        for (unit, words) in table { for w in words { map[w] = unit } }
        return map
    }()

    private static let sizeWords: [String: PortionSize] = {
        var map: [String: PortionSize] = [:]
        for size in PortionSize.allCases { for w in size.servingWords { map[w] = size } }
        map["big"] = .large
        map["regular"] = .medium
        return map
    }()

    private static let slotWords: [String: MealSlot] = [
        "فطور": .breakfast, "افطار": .breakfast, "ريوق": .breakfast, "فطوري": .breakfast, "breakfast": .breakfast,
        "غداء": .lunch, "غدا": .lunch, "غدائي": .lunch, "lunch": .lunch,
        "عشاء": .dinner, "عشا": .dinner, "عشائي": .dinner, "dinner": .dinner, "supper": .dinner,
        "سناك": .snack, "سناكس": .snack, "snack": .snack, "snacks": .snack,
    ]

    /// Words that carry no food meaning in a meal sentence.
    private static let filler: Set<String> = [
        "اكلت", "تناولت", "شربت", "فطرت", "تغديت", "تعشيت", "سجل", "اضف", "اضافه", "ابي", "ابغى", "ابغي",
        "وجبه", "وجبتي", "على", "علي", "في", "من", "حق", "مال", "تقريبا", "حوالي", "اليوم", "الصبح", "بعض", "شويه",
        "i", "ate", "had", "drank", "eat", "drink", "log", "add", "for", "of", "the", "some", "today", "my",
        "about", "around", "approx", "approximately", "meal", "x",
    ]

    /// Hard separators: commas, Arabic comma, plus, semicolons and new lines.
    static func segments(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        let chars = Array(westernDigits(text))
        for (i, ch) in chars.enumerated() {
            let nextIsDigit = i + 1 < chars.count && chars[i + 1].isNumber
            let prevIsDigit = i > 0 && chars[i - 1].isNumber
            let isSeparator = "،;+\n&".contains(ch) || (ch == "," && !(prevIsDigit && nextIsDigit))
            if isSeparator {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Normalized tokens; numbers keep their decimal point, digits are split from attached letters.
    static func tokens(_ text: String) -> [String] {
        var spaced = ""
        var previous: Character?
        for ch in westernDigits(text) {
            if let p = previous, (p.isNumber && ch.isLetter) || (p.isLetter && ch.isNumber) { spaced.append(" ") }
            switch ch {
            case "½": spaced.append(" 0.5 ")
            case "¼": spaced.append(" 0.25 ")
            default: spaced.append(ch)
            }
            previous = ch
        }
        var out: [String] = []
        for raw in spaced.split(whereSeparator: \.isWhitespace) {
            let token = raw.replacingOccurrences(of: ",", with: ".")
            if Double(token) != nil, token.first?.isNumber == true {
                out.append(token)
            } else {
                out.append(contentsOf: SearchText.normalize(String(raw)).split(separator: " ").map { stripArticle(String($0)) })
            }
        }
        return out
    }

    /// "الرز" → "رز" (Arabic definite article), for words long enough to keep a stem.
    static func stripArticle(_ word: String) -> String {
        word.hasPrefix("ال") && word.count >= 4 ? String(word.dropFirst(2)) : word
    }

    /// The meal category named in the text, if any ("على الفطور", "for lunch").
    static func slot(in text: String) -> MealSlot? {
        for token in tokens(text) { if let slot = slotWords[token] { return slot } }
        return nil
    }

    /// Splits a phrase's tokens at Arabic "و" joined to a word ("رز ودجاج") and at "and" / "with" / "مع".
    /// A "و…" word is split only when the rest is a known word and the whole word isn't.
    static func splitConjunctions(_ words: [String], isKnown: (String) -> Bool) -> [[String]] {
        var groups: [[String]] = [[]]
        for word in words {
            if ["و", "and", "with", "مع", "plus"].contains(word) {
                groups.append([])
                continue
            }
            if word.hasPrefix("و"), word.count >= 3, andFractions[word] == nil, !isKnownWord(word, isKnown) {
                let rest = String(word.dropFirst())
                if isKnownWord(rest, isKnown) || isKnownWord(stripArticle(rest), isKnown) {
                    groups.append([stripArticle(rest)])
                    continue
                }
            }
            groups[groups.count - 1].append(word)
        }
        return groups.filter { !$0.isEmpty }
    }

    private static func isKnownWord(_ word: String, _ isKnown: (String) -> Bool) -> Bool {
        numberWords[word] != nil || unitWords[word] != nil || sizeWords[word] != nil || slotWords[word] != nil
            || isKnown(word) || dualBase(word, isKnown) != nil
    }

    /// Arabic dual: "حبتين" → "حبه", "كوبين" → "كوب", "بيضتين" → "بيضه" when the base is a known word.
    static func dualBase(_ word: String, _ isKnown: (String) -> Bool) -> String? {
        guard word.count >= 5 else { return nil }
        var bases: [String] = []
        if word.hasSuffix("تين") { bases.append(String(word.dropLast(3)) + "ه") }
        if word.hasSuffix("ين") { bases.append(String(word.dropLast(2))) }
        for base in bases where base.count >= 2 {
            if unitWords[base] != nil || isKnown(base) { return base }
        }
        return nil
    }

    /// Reads amount, unit and size out of one item's tokens.
    static func phrase(_ words: [String], isKnown: (String) -> Bool) -> MealPhrase {
        var quantity: Double?
        var unit: PortionUnit?
        var size: PortionSize?
        var food: [String] = []
        var all: [String] = []
        var i = 0
        while i < words.count {
            let word = words[i]
            let next = i + 1 < words.count ? words[i + 1] : nil
            if let value = Double(word), word.first?.isNumber == true {
                quantity = quantity.map { $0 * value } ?? value
            } else if let extra = andFractions[word] {
                quantity = (quantity ?? 1) + extra
            } else if word == "ملعقه" || word == "معلقه", let next, sizeWords[next] == .small {
                unit = .teaspoon
                i += 1
            } else if let u = unitWords[word] {
                unit = u
            } else if let value = numberWords[word] {
                quantity = quantity.map { $0 * value } ?? value
            } else if let s = sizeWords[word] {
                size = s
            } else if slotWords[word] != nil || filler.contains(word) {
                // Not part of the food's name.
            } else if let base = dualBase(word, isKnown) {
                quantity = (quantity ?? 1) * 2
                if let u = unitWords[base] { unit = u } else { food.append(base) }
                all.append(base)
                i += 1
                continue
            } else {
                food.append(word)
            }
            all.append(word)
            i += 1
        }
        return MealPhrase(foodWords: food, tokens: all, quantity: quantity, unit: unit, size: size)
    }

    /// A weight typed by hand: "150", "١٥٠", "٢٥٫٥", "25,5", "1,000", "1٬000", "150 غ", "150g".
    /// Nil when there is no positive number.
    static func typedGrams(_ text: String) -> Double? {
        var digits = ""
        for ch in westernDigits(text) {
            if ch.isASCII, ch.isNumber { digits.append(ch) }
            else if ch == "." || ch == "," { digits.append(ch) }
            else if ch == "\u{066C}" || ch == "'" { continue }          // Arabic thousands separator
            else if ch.isWhitespace || ch.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .format }) {
                if !digits.isEmpty, digits.last?.isNumber == true { continue }
            } else if !digits.isEmpty {
                break                                                    // a unit after the number
            }
        }
        // A comma with exactly three digits after it groups thousands; otherwise it is the decimal point.
        if let comma = digits.firstIndex(of: ","), !digits.contains(".") {
            let after = digits[digits.index(after: comma)...]
            digits = after.count == 3 && !after.contains(",")
                ? digits.replacingOccurrences(of: ",", with: "")
                : digits.replacingOccurrences(of: ",", with: ".")
        } else {
            digits = digits.replacingOccurrences(of: ",", with: "")
        }
        while digits.last == "." { digits.removeLast() }
        guard let value = Double(digits), value > 0, value.isFinite else { return nil }
        return value
    }

    /// Arabic-Indic and Persian digits → ASCII, Arabic decimal separator → ".".
    static func westernDigits(_ text: String) -> String { IntentParser.westernDigits(text) }
}
