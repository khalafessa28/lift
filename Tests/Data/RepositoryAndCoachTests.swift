import Foundation
import SwiftData
import Testing
@testable import Lift

@MainActor
@Suite("Repository, coach and transfer")
struct RepositoryAndCoachTests {
    let container: ModelContainer
    let repo: NutritionRepository
    let library: FoodLibrary
    let calendar: Calendar

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        calendar = c
        repo = NutritionRepository(context: container.mainContext, calendar: c)
        library = try FoodLibrary.loadBundled()
    }

    func at(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    func setUpOwner() {
        let p = repo.profile()
        p.sex = .male
        p.birthYear = 1996
        p.heightCm = 180
        p.activity = .moderate
        p.goal = .recomposition
        repo.logWeight(kg: 85, date: at(day: 8, hour: 7))
    }

    @Test func ageIsGregorianEvenWithHijriCalendar() {
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9))!
        #expect(UserProfile.age(birthYear: 1995, on: date) == 31)
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = TimeZone(identifier: "UTC")!
        #expect(hijri.component(.year, from: date) != 2026)   // the trap this guards against
    }

    @Test func profileIsASingleton() {
        let a = repo.profile()
        let b = repo.profile()
        #expect(a === b)
    }

    @Test func logsSnapshotsAndTotals() throws {
        let chicken = try #require(library.food(id: "chicken-breast-grilled"))
        repo.logLibraryFood(chicken, serving: chicken.defaultServing, quantity: 1, slot: .lunch, date: at(day: 8, hour: 13))
        repo.quickAdd(title: "Shake", protein: 30, carbs: 10, fat: 2, slot: .snack, date: at(day: 8, hour: 17))
        repo.quickAdd(title: "Yesterday", protein: 10, carbs: 10, fat: 10, slot: .snack, date: at(day: 7, hour: 17))

        let totals = repo.totals(on: at(day: 8, hour: 0))
        #expect(abs(totals.protein - 76.5) < 0.001)                   // 46.5 + 30
        #expect(repo.entries(on: at(day: 8, hour: 0)).count == 2)
        #expect(repo.entries(on: at(day: 8, hour: 0)).last?.kcal == 178) // 120 + 40 + 18
    }

    @Test func rescaleKeepsProportions() {
        let e = repo.quickAdd(title: "x", protein: 20, carbs: 10, fat: 5, slot: .snack, date: at(day: 8, hour: 9))
        e.rescale(to: 2)
        #expect(e.protein == 40)
        #expect(e.kcal == 2 * (80 + 40 + 45))
    }

    @Test func copyDayKeepsTimeOfDay() {
        repo.quickAdd(title: "Breakfast", protein: 20, carbs: 30, fat: 10, slot: .breakfast, date: at(day: 7, hour: 8))
        let copied = repo.copyDay(from: at(day: 7, hour: 0), to: at(day: 8, hour: 0))
        #expect(copied.count == 1)
        #expect(copied[0].date == at(day: 8, hour: 8))
        #expect(copied[0].slot == .breakfast)
    }

    @Test func savedMealsLogAsSnapshots() {
        let a = repo.quickAdd(title: "Eggs", protein: 12, carbs: 1, fat: 10, slot: .breakfast, date: at(day: 7, hour: 8))
        let b = repo.quickAdd(title: "Bread", protein: 5, carbs: 30, fat: 1, slot: .breakfast, date: at(day: 7, hour: 8))
        let meal = repo.saveMeal(name: "My breakfast", slot: .breakfast, from: [a, b])
        #expect(meal.totals.protein == 17)
        let logged = repo.logMeal(meal, slot: .breakfast, date: at(day: 8, hour: 8))
        #expect(logged.count == 2)
        #expect(repo.totals(on: at(day: 8, hour: 0)).protein == 17)
    }

    @Test func noWeightMeansNoTargets() {
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 12))
        #expect(s.needsWeight)
        #expect(s.suggestions.isEmpty)
    }

    @Test func coachFlagsTheGapAndSuggestsWhatFits() {
        setUpOwner()
        // Breakfast high in fat, low in protein.
        repo.quickAdd(title: "Pastries", protein: 10, carbs: 60, fat: 45, slot: .breakfast, date: at(day: 8, hour: 9))
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 12), stepsToday: 3000)

        #expect(s.targets?.macros.protein == 170)          // 2.0 g/kg × 85 (age 30 in 2026)
        // At noon the default category is lunch, with one main meal left after it.
        #expect(s.slot == .lunch)
        #expect(s.mealsLeft == 1)
        #expect(s.suggestions.count == 4)
        // The pastries used most of the fat: what's suggested fills the rest without going over it.
        let left = try! #require(s.status?.remaining)
        #expect(s.suggestions.allSatisfy { $0.macros.fat <= max(0, left.fat) })
        #expect(s.suggestions.allSatisfy { $0.macros.kcal <= left.kcal })
    }

    @Test func coachAdvisesCompensationForSurplus() {
        setUpOwner()
        repo.quickAdd(title: "Feast", protein: 120, carbs: 300, fat: 140, slot: .dinner, date: at(day: 8, hour: 20))
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 21), stepsToday: 5000)
        let plan = try! #require(s.compensation)
        #expect(plan.surplusKcal > 100)
        #expect(plan.actions.contains { if case .extraSteps = $0 { true } else { false } })
        #expect(s.status?.flags.contains(.over(.fat)) == true)
    }

    @Test func coachLogsASuggestion() throws {
        setUpOwner()
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 12))
        let first = try #require(s.suggestions.first)
        coach.log(first, slot: s.slot, date: at(day: 8, hour: 12))
        #expect(abs(repo.totals(on: at(day: 8, hour: 0)).protein - first.macros.protein) < 0.001)
    }

    @Test func streaksAndWeekInsights() {
        setUpOwner()
        for d in 1...7 {   // a week of low protein, ending yesterday
            repo.quickAdd(title: "Day", protein: 110, carbs: 300, fat: 70, kcal: 2400, slot: .lunch,
                          date: at(day: d, hour: 13), source: .import)   // a whole-day total = complete day
        }
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 8))
        #expect(s.streaks.logged == 7)
        #expect(s.streaks.balanced == 0)          // protein was well short, so no day was balanced
        #expect(s.lastWeek?.insights.contains(.shortOften(.protein, days: 7, of: 7, average: 60)) == true)
        #expect(s.expectedWeeklyChangeKg != nil)
    }

    /// SPEC §10.1: ≥ 7 of the last 14 days with steps → the target uses the measured burn, and body fat → lean-mass BMR.
    @Test func targetsUseMeasuredBurnAndLeanMass() throws {
        setUpOwner()
        let p = repo.profile()
        p.bodyFatPercent = 20
        // Nov 1–7 (yesterday back), 10,000 steps a day; today's partial steps never count.
        var steps: [Date: Int] = [:]
        for d in 1...7 { steps[calendar.startOfDay(for: at(day: d, hour: 12))] = 10_000 }
        steps[calendar.startOfDay(for: at(day: 8, hour: 12))] = 500
        let coach = DailyCoach(repository: repo, library: library, dailySteps: steps)
        let t = try #require(coach.targets(asOf: at(day: 8, hour: 12))?.0)
        let bmr = 370 + 21.6 * 68.0                                // 85 kg × 0.8 lean
        #expect(abs(t.bmr - bmr) < 0.001)
        #expect(abs(t.tdee - (bmr * 1.2 + 10_000 * 0.0004 * 85)) < 1)
        #expect(t.kcalReasons.contains { if case .measuredTDEE(_, 7) = $0 { true } else { false } })
        // Without Health data the activity factor is the fallback.
        let plain = try #require(DailyCoach(repository: repo, library: library).targets(asOf: at(day: 8, hour: 12))?.0)
        #expect(plain.tdee == bmr * 1.55)
    }

    @Test func weekBalanceCountsOnlyCompleteDays() {
        setUpOwner()
        let p = repo.profile()
        p.goal = .fatLoss
        p.weeklyRateKg = 0.5
        p.goalStartDate = at(day: 1, hour: 0)
        // Nov 2–7: 1,836 kcal a day (complete), 1,000 under a 2,836 TDEE. Nov 8: 900 kcal, under half the target.
        for d in 2...7 {
            repo.quickAdd(title: "Morning", protein: 60, carbs: 120, fat: 40, kcal: 1000, slot: .breakfast, date: at(day: d, hour: 10))
            repo.quickAdd(title: "Maghrib", protein: 60, carbs: 120, fat: 40, kcal: 836, slot: .dinner, date: at(day: d, hour: 18))
        }
        repo.quickAdd(title: "Morning", protein: 50, carbs: 100, fat: 30, kcal: 900, slot: .breakfast, date: at(day: 8, hour: 10))
        let coach = DailyCoach(repository: repo, library: library)
        let s = coach.snapshot(now: at(day: 8, hour: 12))
        #expect(!s.dayComplete)
        #expect(s.targets?.macros.kcal == 2290)                 // fat loss 0.5 kg/week
        let c = try! #require(s.cumulative)
        #expect(c.countedDays == 6)                            // today is not complete yet
        #expect(abs(c.delta - 6 * 1000.5) < 1)                 // burn 2836.5 − 1836
        #expect(s.week != nil)
        if case .needsData = s.calibration {} else { Issue.record("one weigh-in can't calibrate") }
        repo.setCompletion(true, on: at(day: 8, hour: 0))
        #expect(coach.snapshot(now: at(day: 8, hour: 12)).dayComplete)
    }

    @Test func allergensAndDislikesNeverReachSuggestions() throws {
        setUpOwner()
        let p = repo.profile()
        var prefs = p.preferences
        prefs.allergens = [.milk, .fish]
        prefs.disliked = ["lib:chicken-breast-grilled"]
        p.preferences = prefs
        let s = DailyCoach(repository: repo, library: library).snapshot(now: at(day: 8, hour: 12))
        #expect(!s.suggestions.isEmpty)
        for item in s.suggestions {
            #expect(item.ref != "lib:chicken-breast-grilled")
            if let food = library.food(ref: item.ref) {
                #expect(food.allergenSet.isDisjoint(with: [.milk, .fish]))
            }
        }
    }

    @Test func recentMealsCanBeLoggedAgain() throws {
        let bread = try #require(library.food(id: "arabic-bread"))
        let egg = try #require(library.food(id: "egg-boiled"))
        repo.logLibraryFood(bread, serving: bread.defaultServing, quantity: 1, slot: .breakfast, date: at(day: 7, hour: 9))
        repo.logLibraryFood(egg, serving: egg.servings[1], quantity: 1, slot: .breakfast, date: at(day: 7, hour: 9))
        repo.quickAdd(title: "Day", protein: 1, carbs: 1, fat: 1, slot: .lunch, date: at(day: 6, hour: 12), source: .import)
        let recent = repo.recentMeals(now: at(day: 8, hour: 10))
        #expect(recent.count == 1)                              // imports are not "meals"
        #expect(recent[0].entries.count == 2)
        repo.relog(recent[0].entries, slot: .breakfast, date: at(day: 8, hour: 10))
        #expect(abs(repo.totals(on: at(day: 8, hour: 0)).kcal - repo.totals(on: at(day: 7, hour: 0)).kcal) < 0.001)
        let usage = repo.usage(now: at(day: 8, hour: 23))
        #expect(usage.counts["lib:arabic-bread"] == 2)
        #expect(usage.counts["lib:egg-boiled"] == 2)
    }

    @Test func exportImportRoundTripAndDeduplicates() throws {
        setUpOwner()
        repo.quickAdd(title: "Lunch", protein: 40, carbs: 60, fat: 20, slot: .lunch, date: at(day: 8, hour: 13))
        let food = FoodItem(nameEn: "Bar", nameAr: "بار", servingName: "1 bar", servingGrams: 60,
                            macros: Macros(kcal: 200, protein: 20, carbs: 20, fat: 7))
        repo.context.insert(food)
        repo.logWaist(cm: 92, date: at(day: 8, hour: 7))
        let data = try DataTransfer.export(repo, now: at(day: 8, hour: 22))

        let other = try Persistence.makeContainer(inMemory: true)
        let target = NutritionRepository(context: other.mainContext, calendar: calendar)
        let first = try DataTransfer.importData(data, into: target, applyProfile: true)
        #expect(first.entries == 1)
        #expect(first.foods == 1)
        #expect(first.weights == 1)
        #expect(first.waist == 1)
        #expect(target.profile().heightCm == 180)

        let again = try DataTransfer.importData(data, into: target)
        #expect(again.entries == 0)
        #expect(again.skippedDuplicates == 1)
        #expect(again.weights == 0)
    }

    /// Items an AI model read keep the model — through copying a day and through export / import (SPEC §18.3).
    @Test func loggedItemsKeepTheModelThatReadThem() throws {
        setUpOwner()
        let food = FoodItem(nameEn: "Mutabbaq", nameAr: "مطبق", servingName: "1 piece", servingGrams: 220,
                            macros: Macros(kcal: 580, protein: 24, carbs: 53, fat: 31))
        repo.context.insert(food)
        let entry = repo.logCustomFood(food, quantity: 1, slot: .dinner, date: at(day: 7, hour: 20))
        entry.aiModel = .geminiArgon
        #expect(entry.aiModelRaw == "gemini-4-argon")

        let copied = repo.copyDay(from: at(day: 7, hour: 0), to: at(day: 8, hour: 0))
        #expect(copied.map(\.aiModel) == [.geminiArgon])

        let data = try DataTransfer.export(repo, now: at(day: 8, hour: 22))
        let other = try Persistence.makeContainer(inMemory: true)
        let target = NutritionRepository(context: other.mainContext, calendar: calendar)
        _ = try DataTransfer.importData(data, into: target)
        #expect(target.entries(from: .distantPast, to: .distantFuture).allSatisfy { $0.aiModel == .geminiArgon })

        let plain = repo.logCustomFood(food, quantity: 1, slot: .lunch, date: at(day: 8, hour: 13))
        #expect(plain.aiModel == nil)
    }

    /// What the owner typed, where the values came from and the grams travel with the entry (SPEC §18.1).
    @Test func loggedItemsKeepWhatWasTyped() throws {
        setUpOwner()
        let food = FoodItem(nameEn: "Tea", nameAr: "شاي", servingName: "1 cup", servingGrams: 240,
                            macros: Macros(kcal: 2, protein: 0, carbs: 0.7, fat: 0))
        repo.context.insert(food)
        let entry = repo.logCustomFood(food, quantity: 2, slot: .breakfast, date: at(day: 7, hour: 8))
        entry.inputText = "كوبين شاي"
        entry.readerRaw = DraftSource.myFood.rawValue
        entry.grams = 480

        let copied = repo.copyDay(from: at(day: 7, hour: 0), to: at(day: 8, hour: 0))
        #expect(copied.first?.inputText == "كوبين شاي")

        let data = try DataTransfer.export(repo, now: at(day: 8, hour: 22))
        let other = try Persistence.makeContainer(inMemory: true)
        let target = NutritionRepository(context: other.mainContext, calendar: calendar)
        _ = try DataTransfer.importData(data, into: target)
        let imported = target.entries(from: .distantPast, to: .distantFuture)
        #expect(imported.count == 2)
        #expect(imported.allSatisfy { $0.inputText == "كوبين شاي" && $0.readerRaw == "myFood" && $0.grams == 480 })

        // Files from before these fields still import, with nothing filled in.
        let old = #"{"entries":[{"date":"2026-11-01T08:00:00Z","slot":"breakfast","title":"Eggs","protein":12,"carbs":1,"fat":10}]}"#
        _ = try DataTransfer.importData(Data(old.utf8), into: target)
        let eggs = target.entries(from: .distantPast, to: .distantFuture).first { $0.title == "Eggs" }
        #expect(eggs?.inputText == nil && eggs?.grams == nil)
    }

    @Test func importsDailyTotalsWithoutCalories() throws {
        let json = """
        {"version":1,"entries":[
          {"date":"2026-10-01T12:00:00Z","slot":"lunch","title":"Daily total","protein":95,"carbs":250,"fat":85}
        ]}
        """
        let summary = try DataTransfer.importData(Data(json.utf8), into: repo)
        #expect(summary.entries == 1)
        let e = try #require(repo.entries(from: .distantPast, to: .distantFuture).first)
        #expect(e.kcal == 4 * 95 + 4 * 250 + 9 * 85)
        #expect(e.source == .import)
    }
}
