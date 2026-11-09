import Foundation

/// Something the user could eat next: a library food, a user food or a saved meal.
struct FoodCandidate: Equatable, Sendable {
    var id: String
    /// Macros for one typical serving (or the whole saved meal).
    var macros: Macros
    /// Library and user foods may be scaled ×1.5 / ×2; saved meals may not.
    var scalable: Bool
    /// Meal slots this fits; `nil` means any.
    var slots: Set<MealSlot>? = nil
    /// How often it was logged in the last 30 days, 0…1.
    var familiarity: Double = 0
}

enum SuggestionReason: Equatable, Sendable {
    case fillsProtein(grams: Double)
    case highProteinDensity
    case staysUnderFat(gramsLeft: Double)
    case staysUnderCalories(kcalLeft: Double)
    case usualChoice
    case goesOverFat(grams: Double)
    case goesOverCalories(kcal: Double)
}

struct MealSuggestion: Equatable, Sendable {
    var id: String
    var servings: Double
    var macros: Macros
    var score: Double
    var reasons: [SuggestionReason]
}

/// Rule-based, offline meal suggestions — SPEC §11.3.
enum MealSuggester {
    static let multipliers: [Double] = [1, 1.5, 2]

    /// `perSittingProtein` caps the protein one suggestion is expected to fill (SPEC §11.3, §12).
    static func suggest(remaining: Macros, candidates: [FoodCandidate], slot: MealSlot? = nil,
                        mealsLeft: Int = 1, perSittingProtein: Double? = nil, limit: Int = 3) -> [MealSuggestion] {
        let meals = Double(max(1, mealsLeft))
        var budget = Macros(kcal: max(0, remaining.kcal), protein: max(0, remaining.protein),
                            carbs: max(0, remaining.carbs), fat: max(0, remaining.fat)) / meals
        if let cap = perSittingProtein { budget.protein = min(budget.protein, cap) }

        let best = candidates.compactMap { c -> MealSuggestion? in
            if let slot, let slots = c.slots, !slots.contains(slot) { return nil }
            var winner: MealSuggestion?
            for k in c.scalable ? multipliers : [1] {
                let m = c.macros * k
                guard m.kcal > 0 else { continue }
                let s = score(m, budget: budget, familiarity: c.familiarity)
                if winner == nil || s > winner!.score {
                    winner = MealSuggestion(id: c.id, servings: k, macros: m, score: s,
                                            reasons: reasons(m, remaining: remaining, familiarity: c.familiarity))
                }
            }
            return winner
        }

        return best
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
            .prefix(limit)
            .map { $0 }
    }

    private static func score(_ m: Macros, budget: Macros, familiarity: Double) -> Double {
        var s = 0.0
        if budget.protein > 5 {
            s += 0.5 * min(m.protein, budget.protein) / budget.protein
        }
        s += 0.3 * min(1, 4 * m.protein / m.kcal)
        s += 0.1 * min(1, max(0, familiarity))
        if m.kcal > budget.kcal {
            s -= 0.6 * (m.kcal - budget.kcal) / m.kcal
        }
        if m.fat > budget.fat {
            s -= 0.4 * (m.fat - budget.fat) / max(m.fat, 1)
        }
        return s
    }

    private static func reasons(_ m: Macros, remaining: Macros, familiarity: Double) -> [SuggestionReason] {
        var r: [SuggestionReason] = []
        if m.protein >= 10 { r.append(.fillsProtein(grams: m.protein.rounded())) }
        if 4 * m.protein / m.kcal >= 0.4 { r.append(.highProteinDensity) }
        if remaining.fat > 0, m.fat <= remaining.fat {
            r.append(.staysUnderFat(gramsLeft: (remaining.fat - m.fat).rounded()))
        } else if m.fat > max(0, remaining.fat), m.fat > 0 {
            r.append(.goesOverFat(grams: (m.fat - max(0, remaining.fat)).rounded()))
        }
        if m.kcal <= remaining.kcal {
            r.append(.staysUnderCalories(kcalLeft: (remaining.kcal - m.kcal).rounded()))
        } else {
            r.append(.goesOverCalories(kcal: (m.kcal - max(0, remaining.kcal)).rounded()))
        }
        if familiarity >= 0.5 { r.append(.usualChoice) }
        return r
    }
}
