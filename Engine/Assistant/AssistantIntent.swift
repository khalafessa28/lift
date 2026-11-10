import Foundation

/// What a typed or spoken request asks for — SPEC §14. Rule-based and offline.
enum AssistantIntent: Equatable, Sendable {
    case logMeal, diet, results, steps, weight, settings
    case proteinLeft, caloriesLeft, suggestMeal
    /// "What's left today?" — all four values alike.
    case remainingToday
    case logWeight(kg: Double)
    case unknown
}

enum IntentParser {
    /// Keywords go through the same normalization as the text (e.g. ئ → ي), so they always match.
    private static func any(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains(SearchText.normalize($0)) }
    }

    private static let question = ["كم", "باقي", "متبقي", "بقي", "left", "how much", "how many", "remaining"]

    static func parse(_ raw: String) -> AssistantIntent {
        let text = SearchText.normalize(westernDigits(raw))
        guard !text.isEmpty else { return .unknown }

        if any(text, ["وزن", "weight", "weigh", "ميزان"]), let kg = number(in: raw), (25...350).contains(kg) {
            return .logWeight(kg: kg)
        }
        if any(text, ["بروتين", "protein"]), any(text, question) {
            return .proteinLeft
        }
        if any(text, ["سعر", "كالوري", "calorie", "kcal"]), any(text, question) {
            return .caloriesLeft
        }
        if any(text, ["اقترح", "اقتراح", "suggest", "what should i eat", "what to eat", "وش اكل", "شو اكل", "ماذا اكل", "ايش اكل"]) {
            return .suggestMeal
        }
        if any(text, ["سجل", "تسجيل", "اكلت", "log", "i ate", "add food", "add a meal"]),
           any(text, ["وجبه", "اكل", "فطور", "غدا", "عشا", "سناك", "meal", "food", "ate", "breakfast", "lunch", "dinner", "snack"]) {
            return .logMeal
        }
        if any(text, ["خطو", "step", "مشي", "walk"]) { return .steps }
        if any(text, ["وزن", "weight", "weigh", "ميزان"]) { return .weight }
        if any(text, ["باقي", "متبقي", "بقي", "left", "remaining"]) { return .remainingToday }
        if any(text, ["نتائج", "نتيجه", "تقدم", "progress", "result", "توقع", "expected"]) { return .results }
        if any(text, ["نظام", "تقرير", "report", "diet", "ماكروز", "macros", "يومي", "today"]) { return .diet }
        if any(text, ["وجبه", "meal", "اكل", "food"]) { return .logMeal }
        if any(text, ["اعدادات", "settings"]) { return .settings }
        return .unknown
    }

    /// Arabic-Indic and Persian digits → ASCII, Arabic decimal separator → ".".
    static func westernDigits(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669: out.append(Character(UnicodeScalar(scalar.value - 0x0660 + 48)!))
            case 0x06F0...0x06F9: out.append(Character(UnicodeScalar(scalar.value - 0x06F0 + 48)!))
            case 0x066B: out.append(".")
            default: out.append(Character(scalar))
            }
        }
        return out
    }

    /// First decimal number in the text, e.g. "وزني ٨٤٫٥" → 84.5.
    static func number(in text: String) -> Double? {
        let ascii = westernDigits(text).replacingOccurrences(of: ",", with: ".")
        guard let range = ascii.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Double(ascii[range])
    }
}
