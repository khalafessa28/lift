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

enum MacroKind: Equatable, Sendable {
    case protein, carbs, fat
}

/// Why a food is suggested. No macro is singled out unless the food would go over it (SPEC §11.3).
enum SuggestionReason: Equatable, Sendable {
    /// Covers a good share of every value still open, without going over any.
    case fitsWhatsLeft
    case staysUnderCalories(kcalLeft: Double)
    case usualChoice
    case goesOver(MacroKind, grams: Double)
    case goesOverCalories(kcal: Double)
}

struct MealSuggestion: Equatable, Sendable {
    var id: String
    var servings: Double
    var macros: Macros
    var score: Double
    var reasons: [SuggestionReason]
}

/// Rule-based, offline meal suggestions — SPEC §11.3. Calories, protein, carbs and fat count alike:
/// a food ranks high when it fills what is left of all of them and goes over none.
enum MealSuggester {
    static let multipliers: [Double] = [1, 1.5, 2]

    /// Below these a value counts as met: it no longer adds to the fit, and any more of it is overshoot.
    static let floor = Macros(kcal: 50, protein: 5, carbs: 5, fat: 5)
    /// Overshoot is measured against at least these amounts, so a trace of a met value costs little.
    static let overshootScale = Macros(kcal: 300, protein: 15, carbs: 15, fat: 15)

    /// `perSittingKcal` caps the size of one suggestion (the whole budget is scaled down, keeping its
    /// proportions); `perSittingProtein` caps the protein one sitting is expected to fill (SPEC §11.3, §12).
    static func suggest(remaining: Macros, candidates: [FoodCandidate], slot: MealSlot? = nil,
                        mealsLeft: Int = 1, perSittingKcal: Double? = nil, perSittingProtein: Double? = nil,
                        limit: Int = 3) -> [MealSuggestion] {
        let meals = Double(max(1, mealsLeft))
        var budget = Macros(kcal: max(0, remaining.kcal), protein: max(0, remaining.protein),
                            carbs: max(0, remaining.carbs), fat: max(0, remaining.fat)) / meals
        if let cap = perSittingKcal, budget.kcal > cap, budget.kcal > 0 { budget = budget * (cap / budget.kcal) }
        if let cap = perSittingProtein { budget.protein = min(budget.protein, cap) }

        let best = candidates.compactMap { c -> MealSuggestion? in
            if let slot, let slots = c.slots, !slots.contains(slot) { return nil }
            var winner: MealSuggestion?
            for k in c.scalable ? multipliers : [1] {
                let m = c.macros * k
                guard m.kcal > 0 else { continue }
                let fit = fit(m, budget: budget)
                let over = overshoot(m, budget: budget)
                let s = 0.6 * fit - over + 0.1 * min(1, max(0, c.familiarity))
                if winner == nil || s > winner!.score {
                    winner = MealSuggestion(id: c.id, servings: k, macros: m, score: s,
                                            reasons: reasons(m, remaining: remaining, fit: fit, overshoot: over,
                                                             familiarity: c.familiarity))
                }
            }
            return winner
        }

        return best
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
            .prefix(limit)
            .map { $0 }
    }

    private static func values(_ m: Macros) -> [Double] { [m.kcal, m.protein, m.carbs, m.fat] }

    /// The average share of each value still open (above the floor) that the food covers, 0…1.
    static func fit(_ m: Macros, budget: Macros) -> Double {
        let shares = zip(zip(values(m), values(budget)), values(floor))
            .filter { pair, floor in pair.1 > floor }
            .map { pair, _ in min(pair.0, pair.1) / pair.1 }
        return shares.isEmpty ? 0 : shares.reduce(0, +) / Double(shares.count)
    }

    /// Penalty for going over: calories weigh 0.6, each macro 0.3; each part is capped at its weight.
    static func overshoot(_ m: Macros, budget: Macros) -> Double {
        let weights = [0.6, 0.3, 0.3, 0.3]
        return zip(zip(values(m), values(budget)), zip(values(overshootScale), weights))
            .map { pair, scaleAndWeight in
                let (amount, room) = pair
                let (scale, weight) = scaleAndWeight
                return weight * min(1, max(0, amount - room) / max(room, scale))
            }
            .reduce(0, +)
    }

    private static func reasons(_ m: Macros, remaining: Macros, fit: Double, overshoot: Double,
                                familiarity: Double) -> [SuggestionReason] {
        var r: [SuggestionReason] = []
        if fit >= 0.5, overshoot < 0.05 { r.append(.fitsWhatsLeft) }
        if m.kcal <= remaining.kcal {
            r.append(.staysUnderCalories(kcalLeft: (remaining.kcal - m.kcal).rounded()))
        } else {
            r.append(.goesOverCalories(kcal: (m.kcal - max(0, remaining.kcal)).rounded()))
        }
        for (kind, amount, left) in [(MacroKind.protein, m.protein, remaining.protein),
                                     (.carbs, m.carbs, remaining.carbs), (.fat, m.fat, remaining.fat)] {
            let over = (amount - max(0, left)).rounded()
            if over >= 1 { r.append(.goesOver(kind, grams: over)) }
        }
        if familiarity >= 0.5 { r.append(.usualChoice) }
        return r
    }
}
