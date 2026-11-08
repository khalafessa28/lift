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
    var kcalOverride: Double?
    var proteinOverride: Double?
    var carbsOverride: Double?
    var fatOverride: Double?
    var weightUnitRaw: String = WeightUnit.kg.rawValue
    var healthEnabled: Bool = false
    var reminderEnabled: Bool = false
    var reminderHour: Int = 20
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
        TargetSettings(proteinPerKg: proteinPerKg, fatPerKg: fatPerKg)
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
