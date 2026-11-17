import Foundation

/// Why an estimated food's values need a second look (SPEC §18.3). The UI turns each case into text.
enum ValueIssue: Equatable, Sendable, Hashable {
    /// The stated kcal is far from 4 × protein + 4 × carbs + 9 × fat.
    case kcalMismatch(stated: Int, fromMacros: Int)
    /// More than 900 kcal per 100 g: denser than pure fat.
    case tooDense
    /// Protein, carbs and fat add up to more than 100 g per 100 g.
    case macrosOver100g
    case negative
    /// One item weighing more than 2 kg.
    case portionTooLarge(grams: Int)
}

/// Sanity checks for values that come from an estimate (the AI), not from the library.
enum ValuePlausibility {
    /// Same tolerance as the library build (Scripts/foods/build_foods.py): 15 % or 12 kcal.
    static let kcalTolerance = 0.15
    static let kcalSlack = 12.0
    static let maxKcalPer100g = 900.0
    static let maxGrams = 2000.0

    static func issues(per100g m: Macros, grams: Double) -> [ValueIssue] {
        var issues: [ValueIssue] = []
        if [m.kcal, m.protein, m.carbs, m.fat].contains(where: { $0 < 0 }) { issues.append(.negative) }
        if m.kcal > maxKcalPer100g { issues.append(.tooDense) }
        if m.protein + m.carbs + m.fat > 100.5 { issues.append(.macrosOver100g) }
        let implied = m.kcalFromMacros
        if issues.isEmpty, abs(implied - m.kcal) > max(kcalTolerance * m.kcal, kcalSlack) {
            issues.append(.kcalMismatch(stated: Int(m.kcal.rounded()), fromMacros: Int(implied.rounded())))
        }
        if grams > maxGrams { issues.append(.portionTooLarge(grams: Int(grams.rounded()))) }
        return issues
    }
}
