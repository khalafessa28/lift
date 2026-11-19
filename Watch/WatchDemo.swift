#if DEBUG
import Foundation

/// `-demo`: a plan like the phone's demo (a gym day today, the squat with past sessions), so the watch can be
/// tried without the phone. Debug builds only.
enum WatchDemo {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }

    static func plan(now: Date = .now, calendar: Calendar = .current) -> WatchPlan {
        let arabic = Locale.current.language.languageCode?.identifier == "ar"
        let past = [LoggedEntry(exerciseId: "Barbell_Squat", plannedSets: 3, plannedRepsMin: 8, plannedReps: 12, plannedRestSeconds: 120,
                                sets: [10, 9, 9].map { LoggedSet(kind: .working, weight: 60, reps: $0, done: true) })]
        let squat = SessionBuilder.entries(for: [
            PlannedExercise(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
            PlannedExercise(exerciseId: "Dumbbell_Bench_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 120),
        ], catalog: TrainingCatalog(exercises: [
            "Barbell_Squat": .init(primary: [.quadriceps], secondary: [.glutes], isCompound: true),
            "Dumbbell_Bench_Press": .init(primary: [.chest], secondary: [.triceps], isCompound: true),
        ])) { $0 == "Barbell_Squat" ? past : [] }
        let session = WatchPlan.Session(planDayId: "demo-A", kind: .gym, title: "Full body A", minutes: 32, exercises: [
            .init(name: arabic ? "سكوات بالبار" : "Barbell Squat", entry: squat[0],
                  best: past[0].sets[0], history: Strength.recordSets(in: past)),
            .init(name: arabic ? "ضغط صدر بالدمبل" : "Dumbbell Bench Press", entry: squat[1], best: nil, history: []),
        ])
        let today = calendar.startOfDay(for: now)
        let days = (0..<WatchPlan.daysAhead).compactMap { offset -> WatchPlan.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return WatchPlan.Day(date: date, weekday: calendar.component(.weekday, from: date),
                                 sessions: offset % 7 == 0 || offset == 3 ? [session] : [])
        }
        return WatchPlan(createdAt: now, days: days)
    }
}
#endif
