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
        case .fatLoss: "Lose weight"
        case .maintain: "Maintain weight"
        case .muscleGain: "Gain weight (muscle)"
        case .recomposition: "Recomposition"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .fatLoss: "A steady calorie deficit at the pace you choose"
        case .maintain: "Eat what you burn and keep your weight"
        case .muscleGain: "A small surplus to build muscle with training"
        case .recomposition: "A mild deficit with high protein: lose fat, build muscle"
        }
    }

    var symbol: String {
        switch self {
        case .fatLoss: "arrow.down.right"
        case .maintain: "equal"
        case .muscleGain: "arrow.up.right"
        case .recomposition: "arrow.triangle.2.circlepath"
        }
    }
}

enum PaceText {
    /// "0.5 kg a week — 550 kcal a day"
    static func option(_ kg: Double) -> String {
        String(localized: "\(kg.decimals(2)) kg a week — \((kg * EnergyEngine.kcalPerKg / 7).whole) kcal a day")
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

extension Allergen {
    var title: LocalizedStringResource {
        switch self {
        case .milk: "Dairy"
        case .egg: "Eggs"
        case .gluten: "Gluten (wheat)"
        case .peanut: "Peanuts"
        case .treeNuts: "Tree nuts"
        case .sesame: "Sesame"
        case .fish: "Fish"
        case .shellfish: "Shellfish"
        case .soy: "Soy"
        }
    }
}

enum AllergenText {
    static func list(_ allergens: Set<Allergen>) -> String {
        Allergen.allCases.filter(allergens.contains).map { String(localized: $0.title) }
            .formatted(.list(type: .and).locale(L10n.locale))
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
        case .bmrLeanMass(let kcal, let lean):
            String(localized: "Resting burn from \(lean.whole) kg lean mass: \(kcal.whole) kcal")
        case .measuredTDEE(let kcal, let days):
            String(localized: "Measured burn, average of \(days.text) days from Health: \(kcal.whole) kcal")
        case .tdee(let kcal, let activity):
            String(localized: "With your activity (\(String(localized: activity.title))): \(kcal.whole) kcal")
        case .goalAdjustment(let goal, let p):
            String(localized: "\(percent(p)) for \(String(localized: goal.title))")
        case .maintain:
            String(localized: "Maintenance: eat what you burn")
        case .lossPace(let kg, let kcal):
            String(localized: "Deficit of \(kcal.whole) kcal a day to lose about \(kg.decimals(2)) kg a week")
        case .gainPace(let kg, let kcal):
            String(localized: "Surplus of \(kcal.whole) kcal a day to gain about \(kg.decimals(2)) kg a week")
        case .rateCapped(let kg):
            String(localized: "Pace limited to \(kg.decimals(2)) kg a week for safety")
        case .deficitCapped(let p):
            String(localized: "Deficit limited to \(p.text)% of your daily burn")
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
        case .fitsWhatsLeft: String(localized: "Fits what's left today")
        case .staysUnderCalories: String(localized: "Fits your calories")
        case .usualChoice: String(localized: "One of your usuals")
        case .goesOver(.protein, let g): String(localized: "\(g.whole) g over your protein target")
        case .goesOver(.carbs, let g): String(localized: "\(g.whole) g over your carbs target")
        case .goesOver(.fat, let g): String(localized: "\(g.whole) g over your fat target")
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
        case .trainingToday:
            String(localized: "Today is a training day: the session is already part of your targets, so it doesn't cover the extra. Any cardio fits best after the session.")
        case .spreadSkipsTrainingDays(let days):
            String(localized: "Your \(days.text) training days this week keep their full calories.")
        }
    }

    static let uncovered = String(localized: "The rest isn't worth chasing — just get back on plan tomorrow.")

    static func insight(_ insight: PeriodInsight) -> String {
        switch insight {
        case .shortOften(let n, let days, let of, let gap):
            String(localized: "\(name(n)) below target on \(days.text) of \(of.text) days — \(amount(gap, n)) short on average.")
        case .overOften(let n, let days, let of, let excess):
            String(localized: "\(name(n)) above target on \(days.text) of \(of.text) days — \(amount(excess, n)) over on average.")
        case .higherOn(let n, let weekdays):
            String(localized: "\(name(n)) runs higher on \(weekdayList(weekdays)).")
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
        case .short(let n): String(localized: "\(name(n)) below target")
        case .over(let n): String(localized: "\(name(n)) above target")
        }
    }

    /// "Calories", "Protein", "Carbs", "Fat".
    static func name(_ n: Nutrient) -> String {
        switch n {
        case .calories: String(localized: "Calories")
        case .protein: String(localized: "Protein")
        case .carbs: String(localized: "Carbs")
        case .fat: String(localized: "Fat")
        }
    }

    /// "45 g", or "300 kcal" for calories.
    static func amount(_ value: Double, _ n: Nutrient) -> String {
        n == .calories ? String(localized: "\(value.whole) kcal") : String(localized: "\(value.whole) g")
    }
}

enum AdherenceText {
    static func title(_ v: AdherenceVerdict) -> String {
        switch v {
        case .onPlan: String(localized: "On plan")
        case .close: String(localized: "Close to plan")
        case .offPlan: String(localized: "Off plan")
        case .beyondPlan: String(localized: "Beyond plan")
        case .notEnoughDays: String(localized: "Too few days")
        }
    }

    static func symbol(_ v: AdherenceVerdict) -> String {
        switch v {
        case .onPlan: "checkmark.circle.fill"
        case .close: "circle.lefthalf.filled"
        case .offPlan: "exclamationmark.circle"
        case .beyondPlan: "hare"
        case .notEnoughDays: "hourglass"
        }
    }

    @MainActor static func tint(_ v: AdherenceVerdict) -> Color {
        switch v {
        case .onPlan: Theme.mint
        case .close: Theme.sky
        case .offPlan, .beyondPlan: Theme.amber
        case .notEnoughDays: .secondary
        }
    }
}

/// Why an estimate needs a second look (SPEC §18.3).
extension ValueIssue {
    var text: String {
        switch self {
        case .kcalMismatch(let stated, let fromMacros):
            String(localized: "Check these values: \(stated.text) kcal per 100 g, but the macros add up to \(fromMacros.text).")
        case .tooDense:
            String(localized: "Check these values: more than 900 kcal per 100 g isn't possible for food.")
        case .macrosOver100g:
            String(localized: "Check these values: protein, carbs and fat add up to more than 100 g per 100 g.")
        case .negative:
            String(localized: "Check these values: a value is below zero.")
        case .portionTooLarge(let grams):
            String(localized: "Check the amount: \(grams.text) g is a very large portion.")
        }
    }
}
