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
    /// Balanced days in a row: all four values within ±10 % (SPEC §12b).
    var balanced = 0
    var steps = 0
    var logged = 0
}

/// Everything the assistant home needs for one moment of one day (SPEC §11–§15).
struct CoachSnapshot: Equatable, Sendable {
    var date: Date
    var goal: NutritionGoal = .fatLoss
    var weightKg: Double?
    var targets: NutritionTargets?
    var status: DayStatus?
    var slot: MealSlot
    /// Eating occasions still likely today (from the clock, not a setting).
    var mealsLeft: Int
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
    /// Waist change in cm a week (SPEC §13, phase 2).
    var waistWeeklyChangeCm: Double?
    var calibration: CalibrationStatus?
    var week: WeekBalance?
    var cumulative: CumulativeBalance?
    /// The last 4 calendar weeks (current last) and the last 30 days — adherence over time (SPEC §15.2).
    var recentWeeks: [WeekBalance] = []
    var month: CumulativeBalance?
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
    /// Health history by start of day, for the measured burn (SPEC §10.1) and the balance (§15.2).
    var dailySteps: [Date: Int] = [:]
    var dailyActive: [Date: Double] = [:]
    /// `Calendar` weekdays the active plan trains on (gym, class or cardio) — for the compensation advisor.
    var trainingWeekdays: Set<Int> = []
    /// A workout was finished today (this app or Health).
    var trainedToday = false
    var suggestionLimit = 4

    private var calendar: Calendar { repository.calendar }

    func targets(asOf now: Date = .now) -> (NutritionTargets, Double)? {
        targetContext(asOf: now).map { ($0.targets, $0.weightKg) }
    }

    /// Targets from the measured burn when Health has enough days (SPEC §10.1). The calibration status only
    /// checks the logging; it never changes the targets (SPEC §15.3).
    func targetContext(asOf now: Date = .now) -> TargetContext? {
        guard let weight = repository.targetWeightKg(asOf: now) else { return nil }
        let profile = repository.profile()
        let body = profile.bodyProfile(weightKg: weight, on: now, calendar: calendar)
        let measured = EnergyEngine.measuredTDEE(days: pastActivity(before: now), bmr: EnergyEngine.bmr(body),
                                                 weightKg: weight)
        let formula = EnergyEngine.targets(for: body, settings: profile.targetSettings, overrides: profile.targetOverrides,
                                           measured: measured)
        let since = calendar.date(byAdding: .day, value: -Calibration.windowDays, to: now)
        let status = Calibration.status(
            completeDays: repository.completeDayRecords(days: Calibration.windowDays, endingOn: now,
                                                        targetKcal: formula.macros.kcal)
                .filter { !calendar.isDate($0.date, inSameDayAs: now) },
            weighIns: repository.weights(since: since).map { WeighIn(date: $0.date, kg: $0.kg) },
            formulaTDEE: formula.tdee, asOf: now, calendar: calendar)
        return TargetContext(targets: formula, weightKg: weight, calibration: status)
    }

    /// The last 14 days before today, oldest first.
    private func pastActivity(before now: Date) -> [DayActivity] {
        let today = calendar.startOfDay(for: now)
        return (1...EnergyEngine.measuredWindowDays).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            return DayActivity(steps: dailySteps[day], activeEnergy: dailyActive[day])
        }
    }

    /// `dailySteps` keys are start-of-day dates.
    func snapshot(now: Date = .now, stepsToday: Int? = nil) -> CoachSnapshot {
        let profile = repository.profile()
        let todayEntries = repository.entries(on: now)
        let mealsLeft = MealTime.occasionsLeft(now: now, calendar: calendar)
        let slot = MealTime.defaultSlot(at: now, calendar: calendar)

        var snapshot = CoachSnapshot(
            date: now, goal: profile.goal, slot: slot, mealsLeft: mealsLeft,
            suggestions: [], stepsToday: stepsToday, stepGoal: profile.stepGoal, streaks: StreakSummary())

        var stepDays = Set(dailySteps.filter { DayAchievement.stepsReached(steps: $0.value, goal: profile.stepGoal) }.keys)
        if let stepsToday, DayAchievement.stepsReached(steps: stepsToday, goal: profile.stepGoal) {
            stepDays.insert(calendar.startOfDay(for: now))
        }
        snapshot.streaks.steps = Streaks.current(achievedDays: stepDays, today: now, calendar: calendar)

        guard let context = targetContext(asOf: now) else { return snapshot }
        let targets = context.targets
        let weight = context.weightKg
        let target = targets.macros
        let eaten = todayEntries.map(\.macros).sum()
        let status = GapAnalyzer.status(eaten: eaten, target: target)
        snapshot.weightKg = weight
        snapshot.targets = targets
        snapshot.status = status
        snapshot.calibration = context.calibration

        snapshot.dayComplete = repository.isComplete(entries: todayEntries, on: now, targetKcal: target.kcal)
        snapshot.suggestions = suggestions(remaining: status.remaining, slot: slot, mealsLeft: max(1, mealsLeft),
                                           weightKg: weight, targetKcal: target.kcal, now: now)
        snapshot.compensation = CompensationAdvisor.plan(CompensationInput(
            eaten: eaten, target: target, bmr: targets.bmr, weightKg: weight,
            stepsToday: stepsToday, stepGoal: profile.stepGoal, mealsLeft: mealsLeft,
            trainingToday: trainedToday || trainingWeekdays.contains(calendar.component(.weekday, from: now)),
            trainingDaysAhead: trainingDaysAhead(from: now)))

        // Streaks over the last 60 days (today included).
        let history = repository.dayRecords(days: 60, endingOn: now)
        snapshot.streaks.balanced = Streaks.current(
            achievedDays: Set(history.filter { DayAchievement.balanced(eaten: $0.eaten, target: target) }.map(\.date)),
            today: now, calendar: calendar)
        snapshot.streaks.logged = Streaks.current(
            achievedDays: Set(history.filter { DayAchievement.logged(eaten: $0.eaten, target: target) }.map(\.date)),
            today: now, calendar: calendar)

        // Energy balance: complete days only, burn from Health in real kcal (SPEC §15.2).
        let goalStart = calendar.startOfDay(for: profile.goalStartDate ?? profile.createdAt)
        let spanDays = max(35, min(366, (calendar.dateComponents([.day], from: goalStart, to: now).day ?? 0) + 1))
        let balanceDays = repository.completeDayRecords(days: spanDays, endingOn: now, targetKcal: target.kcal).map { record in
            let steps = calendar.isDate(record.date, inSameDayAs: now) ? stepsToday : dailySteps[record.date]
            return BalanceDay(date: record.date, intake: record.eaten.kcal,
                              burn: EnergyBalance.burn(bmr: targets.bmr, tdee: targets.tdee, weightKg: weight,
                                                       steps: steps, activeEnergy: dailyActive[record.date]))
        }
        snapshot.week = EnergyBalance.week(days: balanceDays, plannedDailyDeficit: targets.plannedDailyDeficit,
                                           today: now, calendar: calendar)
        snapshot.cumulative = EnergyBalance.cumulative(days: balanceDays, since: goalStart)
        snapshot.recentWeeks = EnergyBalance.weeks(days: balanceDays, plannedDailyDeficit: targets.plannedDailyDeficit,
                                                   count: 4, today: now, calendar: calendar)
        if let monthStart = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now)) {
            snapshot.month = EnergyBalance.cumulative(days: balanceDays, since: monthStart)
        }
        let goalWeight = WeightUnit.isPlausible(kg: profile.targetWeightKg) ? profile.targetWeightKg : nil
        snapshot.targetDate = GoalPlan.targetDate(currentKg: weight, targetKg: goalWeight,
                                                  weeklyChangeKg: targets.weeklyChangeKg, from: now, calendar: calendar)

        // Last 7 days and expected results (complete days).
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            let week = repository.dayRecords(days: 7, endingOn: yesterday)
            snapshot.lastWeek = PeriodAnalyzer.summarize(days: week, target: target, calendar: calendar)
            let fortnight = repository.completeDayRecords(days: 14, endingOn: yesterday, targetKcal: target.kcal)
            if fortnight.count >= PeriodAnalyzer.minimumDays {
                let intake = fortnight.map(\.eaten.kcal).reduce(0, +) / Double(fortnight.count)
                snapshot.expectedWeeklyChangeKg = Projection.expectedWeeklyChange(averageIntakeKcal: intake,
                                                                                tdee: targets.tdee)
            }
        }
        let since = calendar.date(byAdding: .day, value: -WeightTrend.slopeWindowDays, to: now)
        snapshot.observedWeeklyChangeKg = WeightTrend.weeklySlope(
            repository.weights(since: since).map { WeighIn(date: $0.date, kg: $0.kg) }, asOf: now, calendar: calendar)
        snapshot.waistWeeklyChangeCm = WaistTrend.weeklySlope(
            repository.measurements().map { ($0.date, $0.waistCm) }, asOf: now, calendar: calendar)
        return snapshot
    }

    /// The next 7 days, tomorrow first: true where the plan trains. Empty without a plan.
    private func trainingDaysAhead(from now: Date) -> [Bool] {
        guard !trainingWeekdays.isEmpty else { return [] }
        return (1...CompensationAdvisor.maxSpreadDays).map { ahead in
            let date = calendar.date(byAdding: .day, value: ahead, to: now) ?? now
            return trainingWeekdays.contains(calendar.component(.weekday, from: date))
        }
    }

    func suggestions(remaining: Macros, slot: MealSlot, mealsLeft: Int, weightKg: Double? = nil,
                     targetKcal: Double? = nil, now: Date = .now) -> [SuggestionItem] {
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
                                     mealsLeft: mealsLeft,
                                     perSittingKcal: targetKcal.map(MealTime.perSittingKcal(targetKcal:)),
                                     perSittingProtein: weightKg.map(MealTime.perSittingProtein(weightKg:)),
                                     limit: suggestionLimit)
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
