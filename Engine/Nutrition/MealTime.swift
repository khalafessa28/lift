import Foundation

// Meals are logged freely (SPEC §12): any number of entries a day — meals, drinks, snacks — each with a
// time and a category (breakfast, lunch, dinner, snack). Nothing asks the owner how many meals they eat.

/// Default category for an entry from the time it is logged; the owner can always change it.
enum MealTime {
    /// Breakfast 04:00–10:59 · lunch 11:00–15:59 · dinner 16:00–21:59 · snack otherwise.
    static func defaultSlot(at date: Date, calendar: Calendar = .current) -> MealSlot {
        switch calendar.component(.hour, from: date) {
        case 4..<11: .breakfast
        case 11..<16: .lunch
        case 16..<22: .dinner
        default: .snack
        }
    }

    /// Eating occasions still likely today — a neutral default from the clock, not a setting.
    static func occasionsLeft(now: Date, calendar: Calendar = .current) -> Int {
        switch calendar.component(.hour, from: now) {
        case ..<12: 2
        case ..<21: 1
        default: 0
        }
    }

    /// Protein one sitting can reasonably cover: 0.55 g per kg, at least 30 g.
    static func perSittingProtein(weightKg: Double) -> Double {
        max(30, (0.55 * weightKg).rounded())
    }

    /// The most one suggestion should be: 40 % of the day's calories, at least 400 kcal (SPEC §11.3).
    static func perSittingKcal(targetKcal: Double) -> Double {
        max(400, (0.4 * targetKcal).rounded())
    }
}

/// Whether a day's log counts in the energy balance — SPEC §15.2.
/// Everything logged is aggregated; a day counts once at least half the calorie target is logged
/// (or it holds an imported whole-day total), so a day with only a tea logged can't fake a deficit.
/// The owner's own answer always wins.
enum DayCompleteness {
    static let minimumShare = 0.5

    static func isComplete(intakeKcal: Double, targetKcal: Double, hasDayTotal: Bool, override: Bool?) -> Bool {
        if let override { return override }
        if hasDayTotal { return true }
        return targetKcal > 0 && intakeKcal >= targetKcal * minimumShare
    }
}
