import Foundation
import SwiftData

/// Builds what the watch is sent (SPEC phase 2W #1): the next `WatchPlan.daysAhead` days of the active plan,
/// each gym session with the sets a workout started now would get.
@MainActor
struct WatchPlanBuilder {
    let training: TrainingRepository
    let workouts: WorkoutRepository
    let catalog: TrainingCatalog
    /// A plan day's title and an exercise's name in the phone's language.
    let title: (PlanDay) -> String
    let name: (String) -> String
    var unit: WeightUnit = .kg
    var barKg: Double = 20
    var plates: [PlateStock] = PlateCalculator.standardPlates
    var calendar: Calendar = .current

    func plan(now: Date = .now) -> WatchPlan {
        let today = calendar.startOfDay(for: now)
        let finishedToday = workouts.finished().filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
        var histories: [String: [LoggedEntry]] = [:]
        func history(_ id: String) -> [LoggedEntry] {
            if let cached = histories[id] { return cached }
            let found = workouts.history(for: id, before: now)
            histories[id] = found
            return found
        }
        let days = (0..<WatchPlan.daysAhead).compactMap { offset -> WatchPlan.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let sessions = training.planDays(on: date).filter { $0.kind != .rest }.map { day in
                session(day, history: history, logged: offset == 0 && finishedToday.contains { $0.planDayId == day.dayId })
            }
            return WatchPlan.Day(date: date, weekday: calendar.component(.weekday, from: date), sessions: sessions)
        }
        return WatchPlan(createdAt: now, unit: unit, days: days, barKg: barKg, plates: plates)
    }

    private func session(_ day: PlanDay, history: (String) -> [LoggedEntry], logged: Bool) -> WatchPlan.Session {
        var session = WatchPlan.Session(planDayId: day.dayId, kind: day.kind, title: title(day), logged: logged)
        switch day.kind {
        case .gym:
            let entries = SessionBuilder.entries(for: day.sortedItems.map(\.planned), catalog: catalog, history: history)
            session.exercises = entries.map { entry in
                WatchPlan.Exercise(name: name(entry.exerciseId), entry: entry,
                                   best: Strength.bestSet(in: history(entry.exerciseId)),
                                   history: Strength.recordSets(in: history(entry.exerciseId)))
            }
            session.minutes = WeeklyVolume.minutes(of: training.draft(of: day))
        case .cardio:
            session.minutes = day.cardioMinutes
        case .class, .rest:
            break
        }
        return session
    }
}
