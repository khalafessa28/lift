import Foundation
import SwiftData

/// A meal suggestion resolved to something the UI can show and log.
struct SuggestionItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case library, custom, meal }

    var ref: String
    var kind: Kind
    var titleEn: String
    var titleAr: String
    var servingEn: String
    var servingAr: String
    /// Number of servings (library / custom foods) — always 1 for meals.
    var quantity: Double
    var macros: Macros
    var reasons: [SuggestionReason]

    var id: String { ref }
}

struct StreakSummary: Equatable, Sendable {
    var protein = 0
    var steps = 0
    var logged = 0
}

/// Everything the assistant home needs for one moment of one day (SPEC §11–§15).
struct CoachSnapshot: Equatable, Sendable {
    var date: Date
    var pattern: MealPattern = .twoMeals
    var goal: NutritionGoal = .fatLoss
    var weightKg: Double?
    var targets: NutritionTargets?
    var status: DayStatus?
    var slot: MealSlot
    var mealsLeft: [MealSlot]
    var dayComplete = false
    var suggestions: [SuggestionItem]
    var compensation: CompensationPlan?
    var stepsToday: Int?
    var stepGoal: Int
    var streaks: StreakSummary
    /// The 7 days before today.
    var lastWeek: PeriodSummary?
    var expectedWeeklyChangeKg: ClosedRange<Double>?
    var observedWeeklyChangeKg: Double?
    var calibration: CalibrationStatus?
    var week: WeekBalance?
    var cumulative: CumulativeBalance?
    var targetDate: Date?

    /// No weight yet → no targets; onboarding or a weigh-in is needed.
    var needsWeight: Bool { targets == nil }
}

/// Targets with the calibration that produced them.
struct TargetContext: Equatable {
    var targets: NutritionTargets
    var weightKg: Double
    var calibration: CalibrationStatus
}

@MainActor
struct DailyCoach {
    let repository: NutritionRepository
    let library: FoodLibrary
    var suggestionLimit = 4

    private var calendar: Calendar { repository.calendar }

    func targets(asOf now: Date = .now) -> (NutritionTargets, Double)? {
        targetContext(asOf: now).map { ($0.targets, $0.weightKg) }
    }

    /// Formula targets, then calibrated from weigh-ins vs logged intake when enabled (SPEC §15.3).
    func targetContext(asOf now: Date = .now) -> TargetContext? {
        guard let weight = repository.targetWeightKg(asOf: now) else { return nil }
        let profile = repository.profile()
        let body = profile.bodyProfile(weightKg: weight, on: now, calendar: calendar)
        let formula = EnergyEngine.targets(for: body, settings: profile.targetSettings, overrides: profile.targetOverrides)
        let since = calendar.date(byAdding: .day, value: -Calibration.windowDays, to: now)
        let status = Calibration.status(
            completeDays: repository.completeDayRecords(days: Calibration.windowDays, endingOn: now, pattern: profile.mealPattern)
                .filter { !calendar.isDate($0.date, inSameDayAs: now) },
            weighIns: repository.weights(since: since).map { WeighIn(date: $0.date, kg: $0.kg) },
            formulaTDEE: formula.tdee, asOf: now, calendar: calendar)
        guard profile.calibrationEnabled, let k = status.factor else {
            return TargetContext(targets: formula, weightKg: weight, calibration: status)
        }
        let calibrated = EnergyEngine.targets(for: body, settings: profile.targetSettings,
                                              overrides: profile.targetOverrides, calibration: k)
        return TargetContext(targets: calibrated, weightKg: weight, calibration: status)
    }

    /// `dailySteps` keys are start-of-day dates.
    func snapshot(now: Date = .now, stepsToday: Int? = nil, dailySteps: [Date: Int] = [:],
                  dailyActive: [Date: Double] = [:]) -> CoachSnapshot {
        let profile = repository.profile()
        let pattern = profile.mealPattern
        let todayEntries = repository.entries(on: now)
        let logged = Set(todayEntries.map(\.slot))
        let mealsLeft = MealClock.mealsLeft(loggedSlots: logged, now: now, pattern: pattern, calendar: calendar)
        let slot = MealClock.currentSlot(loggedSlots: logged, now: now, pattern: pattern, calendar: calendar)

        var snapshot = CoachSnapshot(
            date: now, pattern: pattern, goal: profile.goal, slot: slot, mealsLeft: mealsLeft,
            dayComplete: repository.isComplete(entries: todayEntries, on: now, pattern: pattern),
            suggestions: [], stepsToday: stepsToday, stepGoal: profile.stepGoal, streaks: StreakSummary())

        var stepDays = Set(dailySteps.filter { DayAchievement.stepsReached(steps: $0.value, goal: profile.stepGoal) }.keys)
        if let stepsToday, DayAchievement.stepsReached(steps: stepsToday, goal: profile.stepGoal) {
            stepDays.insert(calendar.startOfDay(for: now))
        }
        snapshot.streaks.steps = Streaks.current(achievedDays: stepDays, today: now, calendar: calendar)

        guard let context = targetContext(asOf: now) else { return snapshot }
        let targets = context.targets
        let weight = context.weightKg
        let k = targets.calibration
        let target = targets.macros
        let eaten = todayEntries.map(\.macros).sum()
        let status = GapAnalyzer.status(eaten: eaten, target: target)
        snapshot.weightKg = weight
        snapshot.targets = targets
        snapshot.status = status
        snapshot.calibration = context.calibration

        snapshot.suggestions = suggestions(remaining: status.remaining, slot: slot,
                                           mealsLeft: max(1, mealsLeft.count), now: now)
        snapshot.compensation = CompensationAdvisor.plan(CompensationInput(
            eaten: eaten, target: target, bmr: targets.bmr * k, weightKg: weight,
            stepsToday: stepsToday, stepGoal: profile.stepGoal, mealsLeft: mealsLeft.count))

        // Streaks over the last 60 days (today included).
        let history = repository.dayRecords(days: 60, endingOn: now)
        snapshot.streaks.protein = Streaks.current(
            achievedDays: Set(history.filter { DayAchievement.proteinReached(eaten: $0.eaten, target: target) }.map(\.date)),
            today: now, calendar: calendar)
        snapshot.streaks.logged = Streaks.current(
            achievedDays: Set(history.filter { DayAchievement.logged(eaten: $0.eaten, target: target) }.map(\.date)),
            today: now, calendar: calendar)

        // Energy balance: complete days only, burn adjusted by steps and calibration (SPEC §15.2).
        let goalStart = calendar.startOfDay(for: profile.goalStartDate ?? profile.createdAt)
        let spanDays = max(14, min(366, (calendar.dateComponents([.day], from: goalStart, to: now).day ?? 0) + 1))
        let balanceDays = repository.completeDayRecords(days: spanDays, endingOn: now, pattern: pattern).map { record in
            let steps = calendar.isDate(record.date, inSameDayAs: now) ? stepsToday : dailySteps[record.date]
            return BalanceDay(date: record.date, intake: record.eaten.kcal,
                              burn: EnergyBalance.burn(bmr: targets.bmr, tdee: targets.tdee, weightKg: weight,
                                                       steps: steps, activeEnergy: dailyActive[record.date],
                                                       calibration: k))
        }
        snapshot.week = EnergyBalance.week(days: balanceDays, plannedDailyDeficit: targets.plannedDailyDeficit,
                                           today: now, calendar: calendar)
        snapshot.cumulative = EnergyBalance.cumulative(days: balanceDays, since: goalStart, calibration: k)
        let goalWeight = WeightUnit.isPlausible(kg: profile.targetWeightKg) ? profile.targetWeightKg : nil
        snapshot.targetDate = GoalPlan.targetDate(currentKg: weight, targetKg: goalWeight,
                                                  weeklyChangeKg: targets.weeklyChangeKg, from: now, calendar: calendar)

        // Last 7 days and expected results (complete days, calibrated burn).
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            let week = repository.dayRecords(days: 7, endingOn: yesterday)
            snapshot.lastWeek = PeriodAnalyzer.summarize(days: week, target: target, calendar: calendar)
            let fortnight = repository.completeDayRecords(days: 14, endingOn: yesterday, pattern: pattern)
            if fortnight.count >= PeriodAnalyzer.minimumDays {
                let intake = fortnight.map(\.eaten.kcal).reduce(0, +) / Double(fortnight.count)
                snapshot.expectedWeeklyChangeKg = Projection.expectedWeeklyChange(averageIntakeKcal: intake / k,
                                                                                tdee: targets.tdee)
            }
        }
        let since = calendar.date(byAdding: .day, value: -WeightTrend.slopeWindowDays, to: now)
        snapshot.observedWeeklyChangeKg = WeightTrend.weeklySlope(
            repository.weights(since: since).map { WeighIn(date: $0.date, kg: $0.kg) }, asOf: now, calendar: calendar)
        return snapshot
    }

    func suggestions(remaining: Macros, slot: MealSlot, mealsLeft: Int, now: Date = .now) -> [SuggestionItem] {
        let familiarity = repository.familiarity(now: now)
        let prefs = repository.profile().preferences
        var lookup: [String: SuggestionItem] = [:]
        var candidates: [FoodCandidate] = []

        for food in library.foods where food.suggest && prefs.allowsSuggesting(ref: food.ref, allergens: food.allergenSet) {
            let serving = food.defaultServing
            let base = food.macros(grams: serving.grams)
            candidates.append(FoodCandidate(id: food.ref, macros: base, scalable: true, slots: food.slots.map(Set.init),
                                            familiarity: prefs.familiarity(ref: food.ref, base: familiarity[food.ref] ?? 0)))
            lookup[food.ref] = SuggestionItem(ref: food.ref, kind: .library, titleEn: food.nameEn, titleAr: food.nameAr,
                                              servingEn: serving.nameEn, servingAr: serving.nameAr, quantity: 1,
                                              macros: base, reasons: [])
        }
        for food in repository.customFoods() where !prefs.disliked.contains(food.ref) {
            candidates.append(FoodCandidate(id: food.ref, macros: food.macros, scalable: true,
                                            familiarity: prefs.familiarity(ref: food.ref, base: familiarity[food.ref] ?? 0)))
            lookup[food.ref] = SuggestionItem(ref: food.ref, kind: .custom, titleEn: food.nameEn, titleAr: food.nameAr,
                                              servingEn: food.servingName, servingAr: food.servingName, quantity: 1,
                                              macros: food.macros, reasons: [])
        }
        for meal in repository.meals() where !prefs.disliked.contains(meal.ref) {
            candidates.append(FoodCandidate(id: meal.ref, macros: meal.totals, scalable: false,
                                            slots: meal.slot.map { [$0] },
                                            familiarity: max(familiarity[meal.ref] ?? 0, 0.5)))
            lookup[meal.ref] = SuggestionItem(ref: meal.ref, kind: .meal, titleEn: meal.name, titleAr: meal.name,
                                              servingEn: "", servingAr: "", quantity: 1, macros: meal.totals, reasons: [])
        }

        return MealSuggester.suggest(remaining: remaining, candidates: candidates, slot: slot,
                                     mealsLeft: mealsLeft, limit: suggestionLimit)
            .compactMap { s in
                guard var item = lookup[s.id] else { return nil }
                item.quantity = s.servings
                item.macros = s.macros
                item.reasons = s.reasons
                return item
            }
    }

    /// Logs a suggestion as eaten.
    @discardableResult
    func log(_ item: SuggestionItem, slot: MealSlot, date: Date = .now) -> [FoodLogEntry] {
        switch item.kind {
        case .library:
            guard let food = library.food(ref: item.ref) else { return [] }
            return [repository.logLibraryFood(food, serving: food.defaultServing, quantity: item.quantity,
                                              slot: slot, date: date)]
        case .custom:
            guard let food = repository.customFood(ref: item.ref) else { return [] }
            return [repository.logCustomFood(food, quantity: item.quantity, slot: slot, date: date)]
        case .meal:
            guard let meal = repository.meals().first(where: { $0.ref == item.ref }) else { return [] }
            return repository.logMeal(meal, slot: slot, date: date)
        }
    }
}
