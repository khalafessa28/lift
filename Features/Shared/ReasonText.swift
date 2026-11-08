import SwiftUI

// Localized names for engine enums and sentences for engine reasons.
// The Engine stays Foundation-only; all wording lives here (CLAUDE.md).

extension MealSlot {
    var title: LocalizedStringResource {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snack: "Snack"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "leaf"
        }
    }
}

extension ActivityLevel {
    var title: LocalizedStringResource {
        switch self {
        case .sedentary: "Mostly sitting"
        case .light: "Lightly active"
        case .moderate: "Moderately active"
        case .active: "Active"
        case .veryActive: "Very active"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .sedentary: "Desk work, little walking"
        case .light: "Some walking, light exercise 1–3 days a week"
        case .moderate: "On your feet often, or training 3–5 days a week"
        case .active: "Hard training 6–7 days a week"
        case .veryActive: "Physical job plus daily training"
        }
    }
}

extension NutritionGoal {
    var title: LocalizedStringResource {
        switch self {
        case .recomposition: "Recomposition"
        case .fatLoss: "Lose fat"
        case .muscleGain: "Build muscle"
        }
    }
}

extension BiologicalSex {
    var title: LocalizedStringResource {
        switch self {
        case .male: "Male"
        case .female: "Female"
        }
    }
}

extension WeightUnit {
    var title: LocalizedStringResource {
        switch self {
        case .kg: "kg"
        case .lb: "lb"
        }
    }
}

extension CardioKind {
    var title: LocalizedStringResource {
        switch self {
        case .stationaryBike: "stationary bike"
        case .elliptical: "elliptical"
        case .rowing: "rowing"
        case .briskWalk: "brisk walking"
        }
    }
}

enum ReasonText {
    static func percent(_ value: Int) -> String {
        "\u{2066}" + (value > 0 ? "+" : value < 0 ? "−" : "") + abs(value).text + "%\u{2069}"
    }

    static func target(_ reason: TargetReason) -> String {
        switch reason {
        case .bmr(let kcal):
            String(localized: "Resting burn (BMR): \(kcal.whole) kcal")
        case .tdee(let kcal, let activity):
            String(localized: "With your activity (\(String(localized: activity.title))): \(kcal.whole) kcal")
        case .goalAdjustment(let goal, let p):
            String(localized: "\(percent(p)) for \(String(localized: goal.title))")
        case .bmrFloor(let kcal):
            String(localized: "Raised to your resting burn (\(kcal.whole) kcal) — never lower")
        case .proteinPerKg(let g), .fatPerKg(let g):
            String(localized: "\(g.decimals(1)) g per kg of body weight")
        case .fatReducedToFit(let g):
            String(localized: "Lowered to \(g.decimals(2)) g/kg to fit your calories")
        case .carbsRemainder:
            String(localized: "The calories left after protein and fat")
        case .kcalFromMacros:
            String(localized: "Calculated from your macros")
        case .overridden:
            String(localized: "Set by you")
        }
    }

    static func suggestion(_ reason: SuggestionReason) -> String {
        switch reason {
        case .fillsProtein(let g): String(localized: "+\(g.whole) g protein")
        case .highProteinDensity: String(localized: "High protein per calorie")
        case .staysUnderFat: String(localized: "Keeps you under your fat target")
        case .staysUnderCalories: String(localized: "Fits your calories")
        case .usualChoice: String(localized: "One of your usuals")
        case .goesOverFat(let g): String(localized: "\(g.whole) g over your fat target")
        case .goesOverCalories(let k): String(localized: "\(k.whole) kcal over your target")
        }
    }

    static func action(_ action: CompensationAction) -> String {
        switch action {
        case .keepRestLean(let kcal, _):
            String(localized: "Keep the remaining meals lean — about \(kcal.whole) kcal left, with little fat.")
        case .extraSteps(let steps, let total, let kcal):
            String(localized: "Walk \(steps.text) extra steps (today's goal: \(total.text)) — about \(kcal.whole) kcal.")
        case .cardio(let kind, let minutes, let kcal):
            String(localized: "Or \(minutes.text) min of \(String(localized: kind.title)) — about \(kcal.whole) kcal.")
        case .spreadOverDays(let perDay, let days):
            String(localized: "Then about \(perDay.whole) kcal less a day, for the next \(days.text) days.")
        }
    }

    static func note(_ note: CompensationNote) -> String {
        switch note {
        case .fatOverButCaloriesWithinTarget:
            String(localized: "Calories are still within target, so no extra activity is needed if the rest of the day stays lean.")
        case .surplusMostlyFromFat(let kcal):
            String(localized: "\(kcal.whole) kcal of the extra came from fat.")
        }
    }

    static let uncovered = String(localized: "The rest isn't worth chasing — just get back on plan tomorrow.")

    static func insight(_ insight: PeriodInsight) -> String {
        switch insight {
        case .proteinShortOften(let days, let of, let gap):
            String(localized: "Protein short on \(days.text) of \(of.text) days — \(gap.whole) g on average.")
        case .fatOverOften(let days, let of, let excess):
            String(localized: "Fat over target on \(days.text) of \(of.text) days — \(excess.whole) g on average.")
        case .calorieOverOften(let days, let of, let excess):
            String(localized: "Calories over target on \(days.text) of \(of.text) days — \(excess.whole) kcal on average.")
        case .fatHigherOn(let weekdays):
            String(localized: "Fat runs higher on \(weekdayList(weekdays)).")
        case .onTrack(let days):
            String(localized: "On track across \(days.text) logged days.")
        case .notEnoughData:
            String(localized: "Log at least 3 days to see patterns.")
        }
    }

    static func weekdayList(_ weekdays: [Int]) -> String {
        let symbols = L10n.calendar.weekdaySymbols
        let names = weekdays.compactMap { (1...7).contains($0) ? symbols[$0 - 1] : nil }
        return names.formatted(.list(type: .and).locale(L10n.locale))
    }

    static func flag(_ flag: DayFlag) -> String {
        switch flag {
        case .proteinShort: String(localized: "Protein below target")
        case .fatOver: String(localized: "Fat above target")
        case .carbsOver: String(localized: "Carbs above target")
        case .calorieOver: String(localized: "Calories above target")
        }
    }
}
