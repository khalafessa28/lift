import Foundation

/// Energy and macronutrients. `kcal` in kilocalories, the rest in grams.
struct Macros: Equatable, Hashable, Sendable, Codable {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    static let zero = Macros()

    /// Calories implied by the macros (Atwater factors 4 / 4 / 9).
    var kcalFromMacros: Double { 4 * protein + 4 * carbs + 9 * fat }

    static func + (lhs: Macros, rhs: Macros) -> Macros {
        Macros(kcal: lhs.kcal + rhs.kcal, protein: lhs.protein + rhs.protein,
               carbs: lhs.carbs + rhs.carbs, fat: lhs.fat + rhs.fat)
    }

    static func - (lhs: Macros, rhs: Macros) -> Macros {
        Macros(kcal: lhs.kcal - rhs.kcal, protein: lhs.protein - rhs.protein,
               carbs: lhs.carbs - rhs.carbs, fat: lhs.fat - rhs.fat)
    }

    static func * (lhs: Macros, rhs: Double) -> Macros {
        Macros(kcal: lhs.kcal * rhs, protein: lhs.protein * rhs, carbs: lhs.carbs * rhs, fat: lhs.fat * rhs)
    }

    static func / (lhs: Macros, rhs: Double) -> Macros {
        Macros(kcal: lhs.kcal / rhs, protein: lhs.protein / rhs, carbs: lhs.carbs / rhs, fat: lhs.fat / rhs)
    }

    static func += (lhs: inout Macros, rhs: Macros) {
        lhs = lhs + rhs
    }
}

extension Sequence where Element == Macros {
    func sum() -> Macros { reduce(.zero, +) }
}

enum MealSlot: String, CaseIterable, Codable, Sendable, Comparable {
    case breakfast, lunch, dinner, snack

    private var order: Int {
        switch self {
        case .breakfast: 0
        case .lunch: 1
        case .dinner: 2
        case .snack: 3
        }
    }

    static func < (lhs: MealSlot, rhs: MealSlot) -> Bool { lhs.order < rhs.order }
}
