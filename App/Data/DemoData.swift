#if DEBUG
import Foundation
import SwiftData

/// Sample data for simulator checks and design screenshots (launch with `-demo`).
/// Debug builds only; the database is in memory, so nothing is saved.
@MainActor
enum DemoData {
    static func seed(_ repo: NutritionRepository, library: FoodLibrary, now: Date = .now) {
        let cal = repo.calendar
        let profile = repo.profile()
        profile.sex = .male
        profile.birthYear = 1994
        profile.heightCm = 178
        profile.activity = .light
        profile.goal = .fatLoss
        profile.weeklyRateKg = 0.5
        profile.targetWeightKg = 80
        profile.goalStartDate = cal.date(byAdding: .day, value: -8, to: now)
        profile.onboardingDone = true

        for back in stride(from: 21, through: 0, by: -3) {
            if let d = cal.date(byAdding: .day, value: -back, to: now) {
                repo.logWeight(kg: 86.4 - Double(21 - back) * 0.04, date: d)
            }
        }
        for (back, cm) in [(21, 95.0), (10, 94.5), (0, 94.0)] {
            if let d = cal.date(byAdding: .day, value: -back, to: now) { repo.logWaist(cm: cm, date: d) }
        }

        // Four weeks like the owner's log: protein short, fat high at the weekend, a few days unlogged.
        for back in 1...26 where back % 9 != 4 {
            guard let d = cal.date(byAdding: .day, value: -back, to: now),
                  let noon = cal.date(bySettingHour: 13, minute: 0, second: 0, of: d) else { continue }
            let weekend = [6, 7].contains(cal.component(.weekday, from: d))
            let entry = repo.quickAdd(title: "Day total", protein: weekend ? 95 : 118, carbs: 260,
                                      fat: weekend ? 105 : 72, slot: .lunch, date: noon, source: .import)
            entry.titleAr = "إجمالي اليوم"
        }

        // Today: a heavy-ish breakfast.
        if let morning = cal.date(bySettingHour: 8, minute: 30, second: 0, of: now) {
            if let bread = library.food(id: "arabic-bread"), let labneh = library.food(id: "labneh"),
               let egg = library.food(id: "egg-boiled") {
                repo.logLibraryFood(bread, serving: bread.defaultServing, quantity: 1, slot: .breakfast, date: morning)
                repo.logLibraryFood(labneh, serving: labneh.servings[1], quantity: 1, slot: .breakfast, date: morning)
                repo.logLibraryFood(egg, serving: egg.servings[1], quantity: 1, slot: .breakfast, date: morning)
            }
        }

        // Yesterday's dinner (for "log a past meal again") and a favourite.
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           let maghrib = cal.date(bySettingHour: 18, minute: 30, second: 0, of: yesterday),
           let plate = library.food(id: "rice-chicken-plate"), let laban = library.food(id: "laban-drink") {
            repo.logLibraryFood(plate, serving: plate.defaultServing, quantity: 1, slot: .dinner, date: maghrib)
            repo.logLibraryFood(laban, serving: laban.defaultServing, quantity: 1, slot: .dinner, date: maghrib)
        }
        var prefs = profile.preferences
        prefs.favorites = ["lib:protein-milk"]
        prefs.allergens = [.shellfish]
        profile.preferences = prefs
        seedTraining(repo.context, calendar: cal, now: now)
        try? repo.context.save()
    }

    /// A gym day today and three past squat sessions, for the workout, progression and record screens.
    private static func seedTraining(_ context: ModelContext, calendar cal: Calendar, now: Date) {
        let training = TrainingRepository(context: context, calendar: cal)
        let profile = training.profile()
        profile.intakeAt = now
        profile.goal = .recomposition
        let weekday = cal.component(.weekday, from: now)
        training.save(PlanDraft(name: "Demo", source: .template, days: [
            .init(weekday: weekday, kind: .gym, title: "Full body A", items: [
                .init(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
                .init(exerciseId: "Dumbbell_Bench_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
            ]),
        ]), createdAt: cal.date(byAdding: .day, value: -30, to: now) ?? now)
        let workouts = WorkoutRepository(context: context, calendar: cal)
        let past: [(days: Int, weight: Double, reps: [Int])] = [(21, 55, [12, 12, 12]), (14, 60, [9, 8, 8]), (7, 60, [10, 9, 9])]
        for session in past {
            guard let date = cal.date(byAdding: .day, value: -session.days, to: now) else { continue }
            workouts.insert(LoggedWorkout(startedAt: date, endedAt: date.addingTimeInterval(3000), title: "Full body A", entries: [
                .init(exerciseId: "Barbell_Squat", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                      sets: session.reps.map { LoggedSet(kind: .working, weight: session.weight, reps: $0, done: true) }),
            ]))
        }
    }
}
#endif
