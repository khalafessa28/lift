import Foundation

/// Builds what the coach may know (SPEC §19.3): the training profile, goal, sex, age, weight rounded to the
/// kg, the plan, the last 4 weeks of check-ins and the catalogue. Never the diary, Health samples or the name.
@MainActor
struct CoachContextBuilder {
    var nutrition: NutritionRepository
    var training: TrainingRepository
    var library: ExerciseLibrary
    var calendar: Calendar = .current

    func context(now: Date = .now, languageCode: String) -> CoachContext {
        let profile = nutrition.profile()
        let tp = training.profile()
        let plan = training.activePlan()
        let today = calendar.startOfDay(for: now)
        let since = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        let checkIns = training.checkIns(from: since, to: now.addingTimeInterval(1)).map { c in
            CoachContext.CheckIn(daysAgo: calendar.dateComponents([.day], from: calendar.startOfDay(for: c.date),
                                                                 to: today).day ?? 0,
                                 title: c.title, status: c.statusRaw, effort: c.effort, soreness: c.soreness)
        }
        return CoachContext(
            sex: profile.sexRaw,
            age: UserProfile.age(birthYear: profile.birthYear, on: now),
            weightKg: nutrition.latestWeight().map { Int($0.kg.rounded()) },
            goal: profile.goalRaw,
            daysPerWeek: tp.daysPerWeek,
            preferredWeekdays: tp.preferredWeekdays,
            modality: tp.modalityRaw,
            experience: tp.experienceRaw,
            sessionMinutes: tp.sessionMinutes,
            limitations: tp.limitations,
            hasPlan: plan != nil,
            planLines: plan.map { planLines(training.draft(of: $0)) } ?? [],
            checkIns: checkIns,
            exercises: library.exercises.map {
                .init(id: $0.id, nameEn: $0.nameEn, nameAr: $0.nameAr, primary: $0.primaryMuscles.map(\.rawValue),
                      equipment: $0.equipment.rawValue)
            },
            classes: library.classes.map { .init(id: $0.id, nameEn: $0.nameEn, intensity: $0.intensity.rawValue) },
            todayWeekday: calendar.component(.weekday, from: now),
            languageCode: languageCode,
            intakeDone: tp.intakeDone,
            trainingGoal: tp.goalRaw)
    }

    /// "weekday 1 gym Full body A: Barbell_Squat 3×8–12, …" — ids, so the model can edit the plan precisely.
    func planLines(_ draft: PlanDraft) -> [String] {
        draft.trainingDays.sorted { $0.weekday < $1.weekday }.map { day in
            var line = "weekday \(day.weekday) \(day.kind.rawValue)"
            if let label = PlanDayLabel(rawValue: day.title) {
                line += " \(label.rawValue)"
            } else if !day.title.isEmpty {
                line += " \(day.title)"
            }
            if let classId = day.classId { line += " class \(classId)" }
            if let minutes = day.cardioMinutes { line += " \(minutes) min" }
            if !day.items.isEmpty {
                line += ": " + day.items.map { "\($0.exerciseId) \($0.sets)×\($0.repsMin)–\($0.reps)" }
                    .joined(separator: ", ")
            }
            return line
        }
    }
}
