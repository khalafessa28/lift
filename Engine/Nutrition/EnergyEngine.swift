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
    case fatLoss, maintain, muscleGain, recomposition

    /// Lose and gain are driven by a weekly pace (SPEC §15).
    var usesPace: Bool { self == .fatLoss || self == .muscleGain }

    /// Pace choices offered in the UI, kg per week.
    var paceOptions: [Double] {
        switch self {
        case .fatLoss: [0.25, 0.5, 0.75, 1.0]
        case .muscleGain: [0.25, 0.5]
        case .maintain, .recomposition: []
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
    /// Desired pace for fat loss / muscle gain, kg per week (positive).
    var weeklyRateKg: Double = 0.5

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
    case maintain
    case goalAdjustment(goal: NutritionGoal, percent: Int)
    case lossPace(kgPerWeek: Double, kcalPerDay: Double)
    case gainPace(kgPerWeek: Double, kcalPerDay: Double)
    case rateCapped(kgPerWeek: Double)
    case deficitCapped(percent: Int)
    case bmrFloor(kcal: Double)
    case calibrated(percent: Int)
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
    /// Planned body-weight change in real kg per week (negative = loss).
    var weeklyChangeKg: Double = 0
    /// Calibration factor applied to calories (1 = none). See `Calibration`.
    var calibration: Double = 1

    /// Planned daily energy balance in logged units: burn − target (positive = deficit).
    var plannedDailyDeficit: Double { tdee * calibration - macros.kcal }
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

    static let kcalPerKg = 7700.0
    static let recompositionShare = 0.10
    static let maxDeficitShare = 0.25
    static let maxLossShareOfWeight = 0.01
    static let maxGainRateKg = 0.5
    static let minRateKg = 0.1

    private static func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }

    /// `calibration` scales calories into the units the owner actually logs in (SPEC §15.3).
    static func targets(for p: BodyProfile,
                        settings: TargetSettings = TargetSettings(),
                        overrides: TargetOverrides = TargetOverrides(),
                        calibration: Double = 1) -> NutritionTargets {
        let bmr = bmr(p)
        let tdee = tdee(p)
        let weight = p.weightKg

        // Calories from the goal (pace-based for loss/gain), never below BMR — SPEC §15.
        var kcalReasons: [TargetReason] = [.bmr(kcal: bmr), .tdee(kcal: tdee, activity: p.activity)]
        var delta = 0.0   // real kcal per day; negative = deficit
        switch p.goal {
        case .maintain:
            kcalReasons.append(.maintain)
        case .recomposition:
            delta = -tdee * recompositionShare
            kcalReasons.append(.goalAdjustment(goal: .recomposition, percent: -Int(recompositionShare * 100)))
        case .fatLoss:
            var rate = max(minRateKg, settings.weeklyRateKg)
            let maxRate = (weight * maxLossShareOfWeight * 100).rounded(.down) / 100
            if rate > maxRate {
                rate = maxRate
                kcalReasons.append(.rateCapped(kgPerWeek: maxRate))
            }
            var deficit = rate * kcalPerKg / 7
            let cap = tdee * maxDeficitShare
            if deficit > cap {
                deficit = cap
                kcalReasons.append(.deficitCapped(percent: Int(maxDeficitShare * 100)))
            }
            delta = -deficit
            kcalReasons.append(.lossPace(kgPerWeek: round2(deficit * 7 / kcalPerKg), kcalPerDay: deficit.rounded()))
        case .muscleGain:
            var rate = max(minRateKg, settings.weeklyRateKg)
            if rate > maxGainRateKg {
                rate = maxGainRateKg
                kcalReasons.append(.rateCapped(kgPerWeek: maxGainRateKg))
            }
            delta = rate * kcalPerKg / 7
            kcalReasons.append(.gainPace(kgPerWeek: rate, kcalPerDay: delta.rounded()))
        }
        var goalKcal = tdee + delta
        if goalKcal < bmr {
            goalKcal = bmr
            kcalReasons.append(.bmrFloor(kcal: bmr))
        }
        let k = calibration
        goalKcal *= k
        if abs(k - 1) > 0.005 {
            kcalReasons.append(.calibrated(percent: Int((k * 100).rounded())))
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
            carbsReasons: carbsReasons, fatReasons: fatReasons,
            weeklyChangeKg: round2((kcal / max(k, 0.01) - tdee) * 7 / kcalPerKg),
            calibration: k)
    }
}
