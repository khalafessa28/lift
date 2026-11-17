import Foundation
import SwiftData

/// Reads and writes nutrition and body data. Views and view models go through this,
/// never through raw fetches, so the rules of SPEC §3 (snapshots, kg storage) live in one place.
@MainActor
struct NutritionRepository {
    let context: ModelContext
    var calendar: Calendar = .current

    // MARK: Profile

    /// The single profile row; created on first use. If sync ever produced duplicates, the oldest wins.
    func profile() -> UserProfile {
        var descriptor = FetchDescriptor<UserProfile>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first { return existing }
        let profile = UserProfile()
        context.insert(profile)
        return profile
    }

    // MARK: Log

    func entries(on day: Date) -> [FoodLogEntry] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return entries(from: start, to: end)
    }

    /// Entries in `[from, to)`, oldest first.
    func entries(from: Date, to: Date) -> [FoodLogEntry] {
        let descriptor = FetchDescriptor<FoodLogEntry>(
            predicate: #Predicate { $0.date >= from && $0.date < to },
            sortBy: [SortDescriptor(\.date)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func totals(on day: Date) -> Macros {
        entries(on: day).map(\.macros).sum()
    }

    /// Logged days (anything eaten) in the `days` days ending on `endDay`, oldest first.
    func dayRecords(days: Int, endingOn endDay: Date) -> [DayRecord] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDay)) ?? endDay
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        let grouped = Dictionary(grouping: entries(from: start, to: end)) { calendar.startOfDay(for: $0.date) }
        return grouped
            .map { DayRecord(date: $0.key, eaten: $0.value.map(\.macros).sum()) }
            .filter { $0.eaten.kcal > 0 }
            .sorted { $0.date < $1.date }
    }

    @discardableResult
    func logLibraryFood(_ food: LibraryFood, serving: LibraryServing, quantity: Double, slot: MealSlot,
                        date: Date = .now) -> FoodLogEntry {
        let entry = FoodLogEntry(date: date, slot: slot, foodId: food.ref, title: food.nameEn, titleAr: food.nameAr,
                                 servings: quantity, servingLabel: serving.nameEn, servingLabelAr: serving.nameAr,
                                 source: .food, macros: food.macros(grams: serving.grams * quantity))
        context.insert(entry)
        return entry
    }

    @discardableResult
    func logCustomFood(_ food: FoodItem, quantity: Double, slot: MealSlot, date: Date = .now) -> FoodLogEntry {
        let entry = FoodLogEntry(date: date, slot: slot, foodId: food.ref, title: food.nameEn, titleAr: food.nameAr,
                                 servings: quantity, servingLabel: food.servingName, servingLabelAr: food.servingName,
                                 source: .food, macros: food.macros * quantity)
        context.insert(entry)
        return entry
    }

    @discardableResult
    func logMeal(_ meal: MealTemplate, slot: MealSlot, date: Date = .now) -> [FoodLogEntry] {
        meal.sortedItems.map { item in
            let entry = FoodLogEntry(date: date, slot: slot, foodId: item.foodId, title: item.title,
                                     titleAr: item.titleAr, servings: item.servings, servingLabel: item.servingLabel,
                                     servingLabelAr: item.servingLabelAr, source: .meal, macros: item.macros)
            context.insert(entry)
            return entry
        }
    }

    /// Macros only. Calories default to 4p + 4c + 9f when not given.
    @discardableResult
    func quickAdd(title: String, protein: Double, carbs: Double, fat: Double, kcal: Double? = nil,
                  slot: MealSlot, date: Date = .now, source: LogSource = .quick) -> FoodLogEntry {
        var macros = Macros(protein: protein, carbs: carbs, fat: fat)
        macros.kcal = (kcal ?? macros.kcalFromMacros).rounded()
        let entry = FoodLogEntry(date: date, slot: slot, title: title, titleAr: title, source: source, macros: macros)
        context.insert(entry)
        return entry
    }

    /// Copies every entry of `source` day to `target` day, keeping slots and time of day.
    @discardableResult
    func copyDay(from source: Date, to target: Date) -> [FoodLogEntry] {
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: source),
                                             to: calendar.startOfDay(for: target)).day ?? 0
        return entries(on: source).map { old in
            let date = calendar.date(byAdding: .day, value: offset, to: old.date) ?? target
            let entry = FoodLogEntry(date: date, slot: old.slot, foodId: old.foodId, title: old.title,
                                     titleAr: old.titleAr, servings: old.servings, servingLabel: old.servingLabel,
                                     servingLabelAr: old.servingLabelAr, source: old.source, macros: old.macros)
            entry.aiModelRaw = old.aiModelRaw
            entry.inputText = old.inputText
            entry.readerRaw = old.readerRaw
            entry.grams = old.grams
            context.insert(entry)
            return entry
        }
    }

    // MARK: Day completeness (SPEC §15.2)

    func completionOverride(on day: Date) -> DayCompletion? {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        var descriptor = FetchDescriptor<DayCompletion>(predicate: #Predicate { $0.day >= start && $0.day < end })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// `nil` clears the override and returns to the automatic rule.
    func setCompletion(_ complete: Bool?, on day: Date) {
        let existing = completionOverride(on: day)
        switch (existing, complete) {
        case let (row?, value?): row.complete = value
        case let (nil, value?): context.insert(DayCompletion(day: calendar.startOfDay(for: day), complete: value))
        case let (row?, nil): context.delete(row)
        case (nil, nil): break
        }
    }

    /// Counts once half the calorie target is logged, or the day holds an imported total, or the
    /// owner confirmed it (SPEC §15.2).
    func isComplete(entries: [FoodLogEntry], on day: Date, targetKcal: Double) -> Bool {
        DayCompleteness.isComplete(intakeKcal: entries.map(\.kcal).reduce(0, +), targetKcal: targetKcal,
                                   hasDayTotal: entries.contains { $0.source == .import },
                                   override: completionOverride(on: day)?.complete)
    }

    /// Complete logged days in the `days` days ending on `endDay`, oldest first.
    func completeDayRecords(days: Int, endingOn endDay: Date, targetKcal: Double) -> [DayRecord] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDay)) ?? endDay
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        let grouped = Dictionary(grouping: entries(from: start, to: end)) { calendar.startOfDay(for: $0.date) }
        return grouped
            .filter { isComplete(entries: $0.value, on: $0.key, targetKcal: targetKcal) }
            .map { DayRecord(date: $0.key, eaten: $0.value.map(\.macros).sum()) }
            .sorted { $0.date < $1.date }
    }

    // MARK: Foods & meals

    func customFoods(includeArchived: Bool = false) -> [FoodItem] {
        let all = (try? context.fetch(FetchDescriptor<FoodItem>(sortBy: [SortDescriptor(\.nameEn)]))) ?? []
        return includeArchived ? all : all.filter { !$0.isArchived }
    }

    func customFood(ref: String?) -> FoodItem? {
        guard let id = FoodRef.customId(ref) else { return nil }
        var descriptor = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.foodId == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func meals() -> [MealTemplate] {
        (try? context.fetch(FetchDescriptor<MealTemplate>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    @discardableResult
    func saveMeal(name: String, slot: MealSlot?, from entries: [FoodLogEntry]) -> MealTemplate {
        let meal = MealTemplate(name: name, slot: slot)
        context.insert(meal)
        meal.items = entries.enumerated().map { index, e in
            MealTemplateItem(order: index, foodId: e.foodId, title: e.title, titleAr: e.titleAr, servings: e.servings,
                             servingLabel: e.servingLabel, servingLabelAr: e.servingLabelAr, macros: e.macros)
        }
        return meal
    }

    /// How often and how recently each food ref was logged in the last `days` days (imports excluded).
    func usage(days: Int = 30, now: Date = .now) -> (counts: [String: Int], lastUsed: [String: Date]) {
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        var counts: [String: Int] = [:]
        var last: [String: Date] = [:]
        for entry in entries(from: start, to: now) where entry.source != .import {
            guard let ref = entry.foodId else { continue }
            counts[ref, default: 0] += 1
            last[ref] = max(last[ref] ?? .distantPast, entry.date)
        }
        return (counts, last)
    }

    /// Past meals (a day's slot with its items), newest first — for "log it again" (SPEC §16).
    func recentMeals(days: Int = 14, limit: Int = 6, now: Date = .now) -> [(key: RecentMealKey, entries: [FoodLogEntry])] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -days, to: today) ?? today
        let grouped = Dictionary(grouping: entries(from: start, to: today).filter { $0.source != .import }) {
            RecentMealKey(day: calendar.startOfDay(for: $0.date), slot: $0.slot)
        }
        return grouped
            .sorted { $0.key.day != $1.key.day ? $0.key.day > $1.key.day : $0.key.slot < $1.key.slot }
            .prefix(limit)
            .map { ($0.key, $0.value.sorted { $0.date < $1.date }) }
    }

    /// Logs copies of `entries` (snapshots) into `slot` at `date`.
    @discardableResult
    func relog(_ entries: [FoodLogEntry], slot: MealSlot, date: Date = .now) -> [FoodLogEntry] {
        entries.map { old in
            let entry = FoodLogEntry(date: date, slot: slot, foodId: old.foodId, title: old.title, titleAr: old.titleAr,
                                     servings: old.servings, servingLabel: old.servingLabel,
                                     servingLabelAr: old.servingLabelAr, source: old.source == .meal ? .meal : .food,
                                     macros: old.macros)
            context.insert(entry)
            return entry
        }
    }

    /// How often each food/meal ref was logged in the last `days` days, scaled 0…1 by the most frequent.
    func familiarity(days: Int = 30, now: Date = .now) -> [String: Double] {
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        var counts: [String: Int] = [:]
        for entry in entries(from: start, to: now) {
            guard let ref = entry.foodId else { continue }
            counts[ref, default: 0] += 1
        }
        guard let top = counts.values.max(), top > 0 else { return [:] }
        return counts.mapValues { Double($0) / Double(top) }
    }

    // MARK: Body

    func weights(since: Date? = nil) -> [BodyWeight] {
        let descriptor: FetchDescriptor<BodyWeight>
        if let since {
            descriptor = FetchDescriptor(predicate: #Predicate { $0.date >= since }, sortBy: [SortDescriptor(\.date)])
        } else {
            descriptor = FetchDescriptor(sortBy: [SortDescriptor(\.date)])
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func latestWeight() -> BodyWeight? {
        var descriptor = FetchDescriptor<BodyWeight>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Weight used for targets: average of the last 7 days, else the latest (SPEC §10.1).
    func targetWeightKg(asOf now: Date = .now) -> Double? {
        let since = calendar.date(byAdding: .day, value: -60, to: now)
        let recent = weights(since: since).map { WeighIn(date: $0.date, kg: $0.kg) }
        return WeightTrend.recentAverage(recent, asOf: now, calendar: calendar) ?? latestWeight()?.kg
    }

    @discardableResult
    func logWeight(kg: Double, date: Date = .now, source: MeasurementSource = .manual,
                   healthSampleId: String? = nil) -> BodyWeight {
        let weight = BodyWeight(date: date, kg: kg, source: source, healthSampleId: healthSampleId)
        context.insert(weight)
        return weight
    }

    func measurements() -> [BodyMeasurement] {
        (try? context.fetch(FetchDescriptor<BodyMeasurement>(sortBy: [SortDescriptor(\.date)]))) ?? []
    }

    @discardableResult
    func logWaist(cm: Double, date: Date = .now) -> BodyMeasurement {
        let m = BodyMeasurement(date: date, waistCm: cm)
        context.insert(m)
        return m
    }
}
