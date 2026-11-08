import Foundation

enum BiologicalSex: String, CaseIterable, Codable, Sendable {
    case male, female
}

enum ActivityLevel: String, CaseIterable, Codable, Sendable {
    case sedentary, light, moderate, active, veryActive

    var factor: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }
}

enum NutritionGoal: String, CaseIterable, Codable, Sendable {
    case recomposition, fatLoss, muscleGain

    /// Calorie adjustment applied to TDEE, in percent.
    var adjustmentPercent: Int {
        switch self {
        case .recomposition: -10
        case .fatLoss: -20
        case .muscleGain: 10
        }
    }
}

struct BodyProfile: Equatable, Sendable {
    var sex: BiologicalSex
    var ageYears: Int
    var heightCm: Double
    var weightKg: Double
    var activity: ActivityLevel
    var goal: NutritionGoal
}

struct TargetSettings: Equatable, Sendable {
    var proteinPerKg: Double = 2.0
    var fatPerKg: Double = 0.8

    static let proteinPerKgRange: ClosedRange<Double> = 1.6...2.2
    static let minFatPerKg = 0.6
}

struct TargetOverrides: Equatable, Sendable {
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
}

/// Why a target has its value — localized by the UI ("why this number?").
enum TargetReason: Equatable, Sendable {
    case bmr(kcal: Double)
    case tdee(kcal: Double, activity: ActivityLevel)
    case goalAdjustment(goal: NutritionGoal, percent: Int)
    case bmrFloor(kcal: Double)
    case proteinPerKg(gramsPerKg: Double)
    case fatPerKg(gramsPerKg: Double)
    case fatReducedToFit(gramsPerKg: Double)
    case carbsRemainder
    case kcalFromMacros
    case overridden
}

struct NutritionTargets: Equatable, Sendable {
    var macros: Macros
    var bmr: Double
    var tdee: Double
    var kcalReasons: [TargetReason]
    var proteinReasons: [TargetReason]
    var carbsReasons: [TargetReason]
    var fatReasons: [TargetReason]
}

/// Daily energy and macro targets — SPEC §10.1.
enum EnergyEngine {
    /// Mifflin-St Jeor.
    static func bmr(_ p: BodyProfile) -> Double {
        let base = 10 * p.weightKg + 6.25 * p.heightCm - 5 * Double(p.ageYears)
        return p.sex == .male ? base + 5 : base - 161
    }

    static func tdee(_ p: BodyProfile) -> Double {
        bmr(p) * p.activity.factor
    }

    static func targets(for p: BodyProfile,
                        settings: TargetSettings = TargetSettings(),
                        overrides: TargetOverrides = TargetOverrides()) -> NutritionTargets {
        let bmr = bmr(p)
        let tdee = tdee(p)
        let weight = p.weightKg

        // Calories from the goal, never below BMR.
        var kcalReasons: [TargetReason] = [
            .bmr(kcal: bmr),
            .tdee(kcal: tdee, activity: p.activity),
            .goalAdjustment(goal: p.goal, percent: p.goal.adjustmentPercent),
        ]
        var goalKcal = tdee * (1 + Double(p.goal.adjustmentPercent) / 100)
        if goalKcal < bmr {
            goalKcal = bmr
            kcalReasons.append(.bmrFloor(kcal: bmr))
        }
        goalKcal = (goalKcal / 10).rounded() * 10

        // Protein.
        let range = TargetSettings.proteinPerKgRange
        let proteinPerKg = min(max(settings.proteinPerKg, range.lowerBound), range.upperBound)
        var protein = (proteinPerKg * weight).rounded()
        var proteinReasons: [TargetReason] = [.proteinPerKg(gramsPerKg: proteinPerKg)]
        if let o = overrides.protein {
            protein = o
            proteinReasons = [.overridden]
        }

        // Fat.
        let fatPerKg = max(settings.fatPerKg, TargetSettings.minFatPerKg)
        var fat = (fatPerKg * weight).rounded()
        var fatReasons: [TargetReason] = [.fatPerKg(gramsPerKg: fatPerKg)]
        if let o = overrides.fat {
            fat = o
            fatReasons = [.overridden]
        }

        // Final calories.
        let kcal: Double
        if let o = overrides.kcal {
            kcal = o
            kcalReasons = [.overridden]
        } else if let c = overrides.carbs {
            kcal = (4 * protein + 4 * c + 9 * fat).rounded()
            kcalReasons = [.kcalFromMacros]
        } else {
            kcal = goalKcal
        }

        // Carbs are what's left; fat gives way first, down to its floor.
        let carbs: Double
        let carbsReasons: [TargetReason]
        if let c = overrides.carbs {
            carbs = c
            carbsReasons = [.overridden]
        } else {
            var left = kcal - 4 * protein - 9 * fat
            if left < 0, overrides.fat == nil {
                let minFat = (TargetSettings.minFatPerKg * weight).rounded()
                let drop = min(max(0, fat - minFat), (-left / 9).rounded(.up))
                if drop > 0 {
                    fat -= drop
                    left += 9 * drop
                    fatReasons = [.fatReducedToFit(gramsPerKg: (fat / weight * 100).rounded() / 100)]
                }
            }
            carbs = max(0, (left / 4).rounded())
            carbsReasons = [.carbsRemainder]
        }

        return NutritionTargets(
            macros: Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat),
            bmr: bmr, tdee: tdee,
            kcalReasons: kcalReasons, proteinReasons: proteinReasons,
            carbsReasons: carbsReasons, fatReasons: fatReasons)
    }
}
