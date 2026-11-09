import Foundation
import SwiftData

/// The owner's profile and preferences — one row (SPEC §3, nutrition & body).
@Model
final class UserProfile {
    /// What the assistant calls the owner ("Hi, [Name]!").
    var name: String = ""
    var sexRaw: String = BiologicalSex.male.rawValue
    var birthYear: Int = 1995
    var heightCm: Double = 175
    var activityRaw: String = ActivityLevel.light.rawValue
    var goalRaw: String = NutritionGoal.recomposition.rawValue
    var stepGoal: Int = 8000
    var proteinPerKg: Double = 2.0
    var fatPerKg: Double = 0.8
    /// Pace for fat loss / muscle gain, kg per week (SPEC §15.1).
    var weeklyRateKg: Double = 0.5
    var targetWeightKg: Double?
    /// When the current goal / pace started — the cumulative balance counts from here.
    var goalStartDate: Date?
    /// Meal pattern (SPEC §12): two meals (morning + maghrib) by default.
    var mealsPerDay: Int = 2
    var morningMealHour: Int = 10
    var eveningMealHour: Int = 18
    /// Calibrate calories from weigh-ins (SPEC §15.3).
    var calibrationEnabled: Bool = true
    /// Food preferences (SPEC §16), stored as comma-separated text.
    var allergensRaw: String = ""
    var dislikedRaw: String = ""
    var favoritesRaw: String = ""
    /// Bumped when the app needs more Health permissions than were granted before.
    var healthPermissionsVersion: Int = 0
    var kcalOverride: Double?
    var proteinOverride: Double?
    var carbsOverride: Double?
    var fatOverride: Double?
    var weightUnitRaw: String = WeightUnit.kg.rawValue
    var healthEnabled: Bool = false
    var reminderEnabled: Bool = false
    var reminderHour: Int = 17
    var onboardingDone: Bool = false
    var createdAt: Date = Date.now

    init() {}

    var sex: BiologicalSex {
        get { BiologicalSex(rawValue: sexRaw) ?? .male }
        set { sexRaw = newValue.rawValue }
    }

    var activity: ActivityLevel {
        get { ActivityLevel(rawValue: activityRaw) ?? .light }
        set { activityRaw = newValue.rawValue }
    }

    var goal: NutritionGoal {
        get { NutritionGoal(rawValue: goalRaw) ?? .recomposition }
        set { goalRaw = newValue.rawValue }
    }

    var weightUnit: WeightUnit {
        get { WeightUnit(rawValue: weightUnitRaw) ?? .kg }
        set { weightUnitRaw = newValue.rawValue }
    }

    var targetSettings: TargetSettings {
        TargetSettings(proteinPerKg: proteinPerKg, fatPerKg: fatPerKg, weeklyRateKg: weeklyRateKg)
    }

    var preferences: FoodPreferences {
        get {
            FoodPreferences(allergens: FoodPreferences.decodeAllergens(allergensRaw),
                            disliked: FoodPreferences.decodeSet(dislikedRaw),
                            favorites: FoodPreferences.decodeSet(favoritesRaw))
        }
        set {
            allergensRaw = FoodPreferences.encodeAllergens(newValue.allergens)
            dislikedRaw = FoodPreferences.encodeSet(newValue.disliked)
            favoritesRaw = FoodPreferences.encodeSet(newValue.favorites)
        }
    }

    var mealPattern: MealPattern {
        MealPattern(mealsPerDay: mealsPerDay, morningHour: morningMealHour, eveningHour: eveningMealHour)
    }

    var targetOverrides: TargetOverrides {
        TargetOverrides(kcal: kcalOverride, protein: proteinOverride, carbs: carbsOverride, fat: fatOverride)
    }

    /// Birth years are Gregorian, so age is always counted in the Gregorian calendar —
    /// never `Calendar.current`, which is Hijri on many Arabic-region iPhones.
    static func age(birthYear: Int, on date: Date) -> Int {
        max(0, Calendar(identifier: .gregorian).component(.year, from: date) - birthYear)
    }

    func ageYears(on date: Date) -> Int {
        Self.age(birthYear: birthYear, on: date)
    }

    func bodyProfile(weightKg: Double, on date: Date, calendar: Calendar = .current) -> BodyProfile {
        BodyProfile(sex: sex, ageYears: ageYears(on: date), heightCm: heightCm,
                    weightKg: weightKg, activity: activity, goal: goal)
    }
}
