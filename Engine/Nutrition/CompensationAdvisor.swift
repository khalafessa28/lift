import Foundation

enum CardioKind: String, CaseIterable, Codable, Sendable {
    case stationaryBike, elliptical, rowing, briskWalk

    /// 2024 Adult Compendium of Physical Activities, moderate effort (SOURCES.md §5).
    var met: Double {
        switch self {
        case .stationaryBike: 6.8   // bicycling, stationary, general
        case .elliptical: 5.0       // elliptical trainer, moderate effort
        case .rowing: 5.0           // rowing, stationary, < 100 W, moderate effort
        case .briskWalk: 4.8        // walking 3.5–3.9 mph, brisk
        }
    }
}

struct CompensationInput: Equatable, Sendable {
    var eaten: Macros
    var target: Macros
    var bmr: Double
    var weightKg: Double
    var stepsToday: Int?
    var stepGoal: Int
    /// Meals still to come today.
    var mealsLeft: Int
    /// Today is a training day (planned in the active plan, or a workout was logged).
    var trainingToday = false
    /// The coming days, tomorrow first: true where the plan has a training day. Empty = no plan.
    var trainingDaysAhead: [Bool] = []
}

enum CompensationAction: Equatable, Sendable {
    /// Keep the remaining meals lean (fat budget 0) within the calories left.
    case keepRestLean(kcalLeft: Double, mealsLeft: Int)
    /// Walk this many steps on top of the goal (total = goal + steps).
    case extraSteps(steps: Int, totalStepTarget: Int, kcal: Double)
    /// Alternative to the steps.
    case cardio(kind: CardioKind, minutes: Int, kcal: Double)
    /// Eat this much less on each of the coming days (never below BMR).
    case spreadOverDays(kcalPerDay: Double, days: Int)
}

enum CompensationNote: Equatable, Sendable {
    /// Fat is over but calories are within target — lean remaining meals are enough.
    case fatOverButCaloriesWithinTarget
    /// Most of the extra calories came from fat.
    case surplusMostlyFromFat(fatKcal: Double)
    /// Today is a training day: the session is already part of the targets, so it is not counted
    /// against the extra; any cardio goes after the session.
    case trainingToday
    /// Training days in the coming week keep their full calories; only the other days are reduced.
    case spreadSkipsTrainingDays(trainingDays: Int)
}

struct CompensationPlan: Equatable, Sendable {
    var surplusKcal: Double
    var fatExcessGrams: Double
    var actions: [CompensationAction]
    var notes: [CompensationNote]
    /// Calories no reasonable action covers — better to just get back on track.
    var uncoveredKcal: Double
}

/// What to do about a fat or calorie surplus — SPEC §11.4.
enum CompensationAdvisor {
    static let minSurplusKcal = 100.0
    static let minFatExcessGrams = 5.0
    static let kcalPerStepPerKg = 0.0004
    static let stepRounding = 500
    static let maxExtraSteps = 6000
    static let cardioRoundingMinutes = 5
    static let maxCardioMinutes = 45
    static let maxDailyReductionKcal = 150.0
    static let maxSpreadDays = 7

    static func plan(_ input: CompensationInput, cardio: CardioKind = .stationaryBike) -> CompensationPlan {
        let surplus = input.eaten.kcal - input.target.kcal
        let fatExcess = input.eaten.fat - input.target.fat
        var actions: [CompensationAction] = []
        var notes: [CompensationNote] = []
        var uncovered = 0.0

        // 1. Adjust the rest of the day.
        if fatExcess > minFatExcessGrams, input.mealsLeft > 0 {
            actions.append(.keepRestLean(kcalLeft: max(0, -surplus), mealsLeft: input.mealsLeft))
            if surplus < minSurplusKcal {
                notes.append(.fatOverButCaloriesWithinTarget)
            }
        }

        guard surplus >= minSurplusKcal, input.weightKg > 0 else {
            return CompensationPlan(surplusKcal: surplus, fatExcessGrams: fatExcess,
                                    actions: actions, notes: notes, uncoveredKcal: 0)
        }

        // 2. Extra steps on top of the goal.
        let kcalPerStep = kcalPerStepPerKg * input.weightKg
        let stepsNeeded = roundUp(surplus / kcalPerStep, to: Double(stepRounding))
        let steps = min(Int(stepsNeeded), maxExtraSteps)
        let stepKcal = (Double(steps) * kcalPerStep).rounded()
        actions.append(.extraSteps(steps: steps, totalStepTarget: input.stepGoal + steps, kcal: stepKcal))

        // 3. Cardio alternative (net of resting burn).
        let kcalPerMinute = (cardio.met - 1) * 3.5 * input.weightKg / 200
        let minutesNeeded = roundUp(surplus / kcalPerMinute, to: Double(cardioRoundingMinutes))
        let minutes = min(Int(minutesNeeded), maxCardioMinutes)
        let cardioKcal = (Double(minutes) * kcalPerMinute).rounded()
        actions.append(.cardio(kind: cardio, minutes: minutes, kcal: cardioKcal))

        // 4. Spread whatever is left over the coming days, never below BMR, never on a training day.
        let rest = surplus - min(surplus, max(stepKcal, cardioKcal))
        if rest > 1 {
            let horizon = Array(input.trainingDaysAhead.prefix(maxSpreadDays))
            let trainingAhead = horizon.filter { $0 }.count
            let openDays = maxSpreadDays - trainingAhead
            let allowedPerDay = min(maxDailyReductionKcal, max(0, input.target.kcal - input.bmr))
            if allowedPerDay > 0, openDays > 0 {
                let days = min(openDays, Int((rest / allowedPerDay).rounded(.up)))
                let perDay = min(allowedPerDay, rest / Double(days))
                actions.append(.spreadOverDays(kcalPerDay: perDay, days: days))
                uncovered = max(0, rest - perDay * Double(days))
                if trainingAhead > 0 { notes.append(.spreadSkipsTrainingDays(trainingDays: trainingAhead)) }
            } else {
                uncovered = rest
            }
        }

        if fatExcess > 0 {
            let fatKcal = min(surplus, fatExcess * 9)
            if fatKcal >= surplus / 2 {
                notes.append(.surplusMostlyFromFat(fatKcal: fatKcal.rounded()))
            }
        }

        if input.trainingToday { notes.append(.trainingToday) }

        return CompensationPlan(surplusKcal: surplus, fatExcessGrams: fatExcess,
                                actions: actions, notes: notes, uncoveredKcal: uncovered.rounded())
    }

    private static func roundUp(_ value: Double, to step: Double) -> Double {
        (value / step).rounded(.up) * step
    }
}
