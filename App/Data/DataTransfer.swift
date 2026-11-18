import Foundation
import SwiftData

/// Export / import of nutrition and body data as one JSON file (SPEC §4, phase 1A #8).
/// Also the format used to bring in past logs (e.g. a month of daily macro totals).
struct TransferFile: Codable, Equatable {
    /// 2 adds the training section (SPEC §19); 3 adds logged workouts. Older files still import.
    static let currentVersion = 3

    struct Profile: Codable, Equatable {
        var sex: String
        var birthYear: Int
        var heightCm: Double
        var activity: String
        var goal: String
        var stepGoal: Int
        var proteinPerKg: Double
        var fatPerKg: Double
        var kcalOverride: Double?
        var proteinOverride: Double?
        var carbsOverride: Double?
        var fatOverride: Double?
        var weightUnit: String
    }

    struct Entry: Codable, Equatable {
        var date: Date
        var slot: String
        var foodId: String?
        var title: String
        var titleAr: String?
        var servings: Double?
        var servingLabel: String?
        var servingLabelAr: String?
        var source: String?
        var kcal: Double?
        var protein: Double
        var carbs: Double
        var fat: Double
        /// The AI model that read it, when one did (SPEC §18.3).
        var aiModel: String?
        /// What was typed or said, where the values came from, and the grams (since 2026-11-17).
        var inputText: String?
        var reader: String?
        var grams: Double?
    }

    struct Food: Codable, Equatable {
        var foodId: String
        var nameEn: String
        var nameAr: String
        var servingName: String
        var servingGrams: Double
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var barcode: String?
        var isArchived: Bool?
    }

    struct MealItem: Codable, Equatable {
        var foodId: String?
        var title: String
        var titleAr: String
        var servings: Double
        var servingLabel: String
        var servingLabelAr: String
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
    }

    struct Meal: Codable, Equatable {
        var mealId: String
        var name: String
        var slot: String?
        var items: [MealItem]
    }

    struct Weight: Codable, Equatable {
        var date: Date
        var kg: Double
        var source: String?
    }

    struct Waist: Codable, Equatable {
        var date: Date
        var waistCm: Double
    }

    /// Training data (SPEC §19).
    struct Training: Codable, Equatable {
        struct Profile: Codable, Equatable {
            var daysPerWeek: Int
            var preferredWeekdays: [Int]
            var modality: String
            var experience: String
            var sessionMinutes: Int
            var limitations: String
            var barWeightKg: Double?
            var plates: String?
            var showRIR: Bool?
        }

        struct Plan: Codable, Equatable {
            var createdAt: Date
            var isActive: Bool
            var plan: PlanDraft
        }

        var profile: Profile?
        var plans: [Plan] = []
        var checkIns: [CheckInRecord] = []
        /// Finished workouts (version 3).
        var workouts: [LoggedWorkout]?
    }

    var version: Int = currentVersion
    var exportedAt: Date?
    var profile: Profile?
    var entries: [Entry] = []
    var foods: [Food] = []
    var meals: [Meal] = []
    var weights: [Weight] = []
    var waist: [Waist] = []
    var training: Training?

    init(version: Int = currentVersion, exportedAt: Date? = nil, profile: Profile? = nil, entries: [Entry] = [],
         foods: [Food] = [], meals: [Meal] = [], weights: [Weight] = [], waist: [Waist] = [], training: Training? = nil) {
        self.version = version
        self.exportedAt = exportedAt
        self.profile = profile
        self.entries = entries
        self.foods = foods
        self.meals = meals
        self.weights = weights
        self.waist = waist
        self.training = training
    }

    /// Every section is optional, so a hand-made file with only `entries` imports fine.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt)
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile)
        entries = try c.decodeIfPresent([Entry].self, forKey: .entries) ?? []
        foods = try c.decodeIfPresent([Food].self, forKey: .foods) ?? []
        meals = try c.decodeIfPresent([Meal].self, forKey: .meals) ?? []
        weights = try c.decodeIfPresent([Weight].self, forKey: .weights) ?? []
        waist = try c.decodeIfPresent([Waist].self, forKey: .waist) ?? []
        training = try c.decodeIfPresent(Training.self, forKey: .training)
    }
}

struct ImportSummary: Equatable {
    var entries = 0
    var foods = 0
    var meals = 0
    var weights = 0
    var waist = 0
    var plans = 0
    var checkIns = 0
    var workouts = 0
    var skippedDuplicates = 0
}

@MainActor
enum DataTransfer {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func export(_ repo: NutritionRepository, now: Date = .now) throws -> Data {
        let p = repo.profile()
        let entries = repo.entries(from: .distantPast, to: .distantFuture)
        let file = TransferFile(
            exportedAt: now,
            profile: .init(sex: p.sexRaw, birthYear: p.birthYear, heightCm: p.heightCm, activity: p.activityRaw,
                           goal: p.goalRaw, stepGoal: p.stepGoal, proteinPerKg: p.proteinPerKg, fatPerKg: p.fatPerKg,
                           kcalOverride: p.kcalOverride, proteinOverride: p.proteinOverride,
                           carbsOverride: p.carbsOverride, fatOverride: p.fatOverride, weightUnit: p.weightUnitRaw),
            entries: entries.map {
                .init(date: $0.date, slot: $0.slotRaw, foodId: $0.foodId, title: $0.title, titleAr: $0.titleAr,
                      servings: $0.servings, servingLabel: $0.servingLabel, servingLabelAr: $0.servingLabelAr,
                      source: $0.sourceRaw, kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat,
                      aiModel: $0.aiModelRaw, inputText: $0.inputText, reader: $0.readerRaw, grams: $0.grams)
            },
            foods: repo.customFoods(includeArchived: true).map {
                .init(foodId: $0.foodId, nameEn: $0.nameEn, nameAr: $0.nameAr, servingName: $0.servingName,
                      servingGrams: $0.servingGrams, kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat,
                      barcode: $0.barcode, isArchived: $0.isArchived)
            },
            meals: repo.meals().map { meal in
                .init(mealId: meal.mealId, name: meal.name, slot: meal.slotRaw, items: meal.sortedItems.map {
                    .init(foodId: $0.foodId, title: $0.title, titleAr: $0.titleAr, servings: $0.servings,
                          servingLabel: $0.servingLabel, servingLabelAr: $0.servingLabelAr,
                          kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat)
                })
            },
            weights: repo.weights().map { .init(date: $0.date, kg: $0.kg, source: $0.sourceRaw) },
            waist: repo.measurements().map { .init(date: $0.date, waistCm: $0.waistCm) },
            training: trainingSection(TrainingRepository(context: repo.context)))
        return try encoder().encode(file)
    }

    /// Adds the file's data. Exact duplicates (same date, title and macros) are skipped, so importing
    /// the same file twice changes nothing. The profile is applied only when `applyProfile` is true.
    @discardableResult
    static func importData(_ data: Data, into repo: NutritionRepository, applyProfile: Bool = false) throws -> ImportSummary {
        let file = try decoder().decode(TransferFile.self, from: data)
        guard file.version <= TransferFile.currentVersion else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let context = repo.context
        var summary = ImportSummary()

        if applyProfile, let p = file.profile {
            let profile = repo.profile()
            profile.sexRaw = p.sex
            profile.birthYear = p.birthYear
            profile.heightCm = p.heightCm
            profile.activityRaw = p.activity
            profile.goalRaw = p.goal
            profile.stepGoal = p.stepGoal
            profile.proteinPerKg = p.proteinPerKg
            profile.fatPerKg = p.fatPerKg
            profile.kcalOverride = p.kcalOverride
            profile.proteinOverride = p.proteinOverride
            profile.carbsOverride = p.carbsOverride
            profile.fatOverride = p.fatOverride
            profile.weightUnitRaw = p.weightUnit
        }

        let existing = Set(repo.entries(from: .distantPast, to: .distantFuture).map(entryKey))
        for e in file.entries {
            var macros = Macros(protein: e.protein, carbs: e.carbs, fat: e.fat)
            macros.kcal = (e.kcal ?? macros.kcalFromMacros).rounded()
            let entry = FoodLogEntry(date: e.date, slot: MealSlot(rawValue: e.slot) ?? .snack, foodId: e.foodId,
                                     title: e.title, titleAr: e.titleAr ?? e.title, servings: e.servings ?? 1,
                                     servingLabel: e.servingLabel ?? "", servingLabelAr: e.servingLabelAr ?? "",
                                     source: e.source.flatMap(LogSource.init(rawValue:)) ?? .import, macros: macros)
            entry.aiModelRaw = e.aiModel
            entry.inputText = e.inputText
            entry.readerRaw = e.reader
            entry.grams = e.grams
            if existing.contains(entryKey(entry)) {
                summary.skippedDuplicates += 1
                continue
            }
            context.insert(entry)
            summary.entries += 1
        }

        let knownFoods = Set(repo.customFoods(includeArchived: true).map(\.foodId))
        for f in file.foods where !knownFoods.contains(f.foodId) {
            let food = FoodItem(nameEn: f.nameEn, nameAr: f.nameAr, servingName: f.servingName,
                                servingGrams: f.servingGrams,
                                macros: Macros(kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat))
            food.foodId = f.foodId
            food.barcode = f.barcode
            food.isArchived = f.isArchived ?? false
            context.insert(food)
            summary.foods += 1
        }

        let knownMeals = Set(repo.meals().map(\.mealId))
        for m in file.meals where !knownMeals.contains(m.mealId) {
            let meal = MealTemplate(name: m.name, slot: m.slot.flatMap(MealSlot.init(rawValue:)))
            meal.mealId = m.mealId
            context.insert(meal)
            meal.items = m.items.enumerated().map { i, item in
                MealTemplateItem(order: i, foodId: item.foodId, title: item.title, titleAr: item.titleAr,
                                 servings: item.servings, servingLabel: item.servingLabel,
                                 servingLabelAr: item.servingLabelAr,
                                 macros: Macros(kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat))
            }
            summary.meals += 1
        }

        let knownWeights = Set(repo.weights().map { "\(Int($0.date.timeIntervalSince1970))|\($0.kg)" })
        for w in file.weights where !knownWeights.contains("\(Int(w.date.timeIntervalSince1970))|\(w.kg)") {
            repo.logWeight(kg: w.kg, date: w.date,
                           source: w.source.flatMap(MeasurementSource.init(rawValue:)) ?? .manual)
            summary.weights += 1
        }

        let knownWaist = Set(repo.measurements().map { "\(Int($0.date.timeIntervalSince1970))|\($0.waistCm)" })
        for w in file.waist where !knownWaist.contains("\(Int(w.date.timeIntervalSince1970))|\(w.waistCm)") {
            repo.logWaist(cm: w.waistCm, date: w.date)
            summary.waist += 1
        }

        if let training = file.training {
            importTraining(training, into: TrainingRepository(context: context), applyProfile: applyProfile,
                           summary: &summary)
        }
        return summary
    }

    private static func trainingSection(_ training: TrainingRepository) -> TransferFile.Training {
        let p = training.profile()
        return .init(
            profile: .init(daysPerWeek: p.daysPerWeek, preferredWeekdays: p.preferredWeekdays, modality: p.modalityRaw,
                           experience: p.experienceRaw, sessionMinutes: p.sessionMinutes, limitations: p.limitations,
                           barWeightKg: p.barWeightKg, plates: p.platesRaw, showRIR: p.showRIR),
            plans: training.plans().map { .init(createdAt: $0.createdAt, isActive: $0.isActive, plan: training.draft(of: $0)) },
            checkIns: training.allCheckIns().map(training.record(of:)),
            workouts: {
                let repo = WorkoutRepository(context: training.context)
                return repo.finished().reversed().map(repo.record(of:))
            }())
    }

    /// Plans are matched by creation time and name, check-ins by date and title, so a second import adds nothing.
    private static func importTraining(_ file: TransferFile.Training, into training: TrainingRepository,
                                       applyProfile: Bool, summary: inout ImportSummary) {
        if applyProfile, let p = file.profile {
            let profile = training.profile()
            profile.daysPerWeek = p.daysPerWeek
            profile.preferredWeekdays = p.preferredWeekdays
            profile.modalityRaw = p.modality
            profile.experienceRaw = p.experience
            profile.sessionMinutes = p.sessionMinutes
            profile.limitations = p.limitations
            if let bar = p.barWeightKg { profile.barWeightKg = bar }
            if let plates = p.plates { profile.platesRaw = plates }
            if let rir = p.showRIR { profile.showRIR = rir }
        }
        let knownPlans = Set(training.plans().map { "\(Int($0.createdAt.timeIntervalSince1970))|\($0.name)" })
        let hasActive = training.activePlan() != nil
        for p in file.plans where !knownPlans.contains("\(Int(p.createdAt.timeIntervalSince1970))|\(p.plan.name)") {
            training.save(p.plan, activate: p.isActive && !hasActive, createdAt: p.createdAt)
            summary.plans += 1
        }
        let knownCheckIns = Set(training.allCheckIns().map { "\(Int($0.date.timeIntervalSince1970))|\($0.title)" })
        for c in file.checkIns where !knownCheckIns.contains("\(Int(c.date.timeIntervalSince1970))|\(c.title)") {
            training.checkIn(c)
            summary.checkIns += 1
        }
        // Workouts are matched by start time, to the second.
        let workouts = WorkoutRepository(context: training.context)
        let knownWorkouts = Set(workouts.all().map { Int($0.startedAt.timeIntervalSince1970) })
        for w in file.workouts ?? [] where w.endedAt != nil && !knownWorkouts.contains(Int(w.startedAt.timeIntervalSince1970)) {
            workouts.insert(w)
            summary.workouts += 1
        }
    }

    private static func entryKey(_ e: FoodLogEntry) -> String {
        "\(Int(e.date.timeIntervalSince1970))|\(e.title)|\(e.kcal)|\(e.protein)|\(e.carbs)|\(e.fat)"
    }
}
