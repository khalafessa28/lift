import Foundation

/// A food a meal idea may use: one of the rule-based suggestions (SPEC §11.3).
struct MealIdeaCandidate: Equatable, Sendable {
    var id: String
    var macros: Macros
}

/// A meal idea after checking: known foods only, values from the food list.
struct CheckedMealIdea: Equatable, Sendable {
    var ids: [String]
    var total: Macros
}

/// Checks a meal idea put together by the on-device model (SPEC §4, phase 2 #12). The model only picks
/// foods from the candidate list; every number shown comes from the list, never from the model.
enum MealIdeaCheck {
    static let maxItems = 3
    /// The idea may run over what's left by 10 % or 100 kcal, whichever is more.
    static let overShare = 0.10
    static let overKcal = 100.0

    /// Keeps known ids (each once, in order, at most 3). `nil` when nothing known is left, nothing is
    /// left today, or the total runs over what's left by more than the allowance.
    static func check(ids: [String], candidates: [MealIdeaCandidate], remaining: Macros) -> CheckedMealIdea? {
        guard remaining.kcal > 0 else { return nil }
        let byId = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        let kept = ids.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { byId[$0] != nil && seen.insert($0).inserted }
            .prefix(maxItems)
        guard !kept.isEmpty else { return nil }
        let total = kept.compactMap { byId[$0]?.macros }.sum()
        guard total.kcal <= remaining.kcal + max(remaining.kcal * overShare, overKcal) else { return nil }
        return CheckedMealIdea(ids: Array(kept), total: total)
    }
}
