import Foundation
import SwiftData

/// Reads and writes the training profile, plans and check-ins (SPEC §19).
@MainActor
struct TrainingRepository {
    let context: ModelContext
    var calendar: Calendar = .current

    // MARK: Profile

    /// The single training profile row; created on first use. The oldest wins if sync made duplicates.
    func profile() -> TrainingProfile {
        var descriptor = FetchDescriptor<TrainingProfile>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first { return existing }
        let profile = TrainingProfile()
        context.insert(profile)
        return profile
    }

    // MARK: Plans

    func plans() -> [TrainingPlan] {
        (try? context.fetch(FetchDescriptor<TrainingPlan>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    /// The active plan; the newest one if sync left more than one active.
    func activePlan() -> TrainingPlan? {
        plans().first { $0.isActive }
    }

    /// Saves a draft as a new plan. When `activate` is true it becomes the only active plan.
    @discardableResult
    func save(_ draft: PlanDraft, activate: Bool = true, createdAt: Date = .now) -> TrainingPlan {
        let plan = TrainingPlan(name: draft.name, source: draft.source, rationale: draft.rationale)
        plan.aiModelRaw = draft.aiModel
        plan.createdAt = createdAt
        context.insert(plan)
        plan.days = draft.days.enumerated().map { index, d in
            let day = PlanDay(weekday: d.weekday, kind: d.kind, title: d.title, order: index)
            day.focusMuscles = d.focusMuscles
            day.classId = d.classId
            day.cardioMinutes = d.cardioMinutes
            day.items = d.items.enumerated().map { i, item in
                PlanExercise(exerciseId: item.exerciseId, order: i, sets: item.sets, repsMin: item.repsMin,
                             reps: item.reps, restSeconds: item.restSeconds, note: item.note)
            }
            return day
        }
        if activate { self.activate(plan) }
        return plan
    }

    func activate(_ plan: TrainingPlan) {
        for other in plans() { other.isActive = false }
        plan.isActive = true
    }

    func delete(_ plan: TrainingPlan) {
        context.delete(plan)
    }

    /// A plan as plain values.
    func draft(of plan: TrainingPlan) -> PlanDraft {
        PlanDraft(name: plan.name, source: plan.source, rationale: plan.rationale, aiModel: plan.aiModelRaw,
                  days: plan.sortedDays.map { day in
                      .init(weekday: day.weekday, kind: day.kind, title: day.title, focusMuscles: day.focusMuscles,
                            classId: day.classId, cardioMinutes: day.cardioMinutes,
                            items: day.sortedItems.map {
                                .init(exerciseId: $0.exerciseId, sets: $0.sets, repsMin: $0.repsMin, reps: $0.reps,
                                      restSeconds: $0.restSeconds, note: $0.note)
                            })
                  })
    }

    /// The active plan's days for a date's weekday (several when a day holds e.g. gym + class).
    func planDays(on date: Date) -> [PlanDay] {
        let weekday = calendar.component(.weekday, from: date)
        return activePlan()?.sortedDays.filter { $0.weekday == weekday } ?? []
    }

    // MARK: Check-ins

    /// Check-ins in `[from, to)`, oldest first.
    func checkIns(from: Date, to: Date) -> [SessionCheckIn] {
        let descriptor = FetchDescriptor<SessionCheckIn>(
            predicate: #Predicate { $0.date >= from && $0.date < to },
            sortBy: [SortDescriptor(\.date)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func allCheckIns() -> [SessionCheckIn] {
        checkIns(from: .distantPast, to: .distantFuture)
    }

    func checkIns(on day: Date) -> [SessionCheckIn] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return checkIns(from: start, to: end)
    }

    /// Records how a session went. A second check-in for the same plan day on the same date replaces the first.
    @discardableResult
    func checkIn(_ record: CheckInRecord) -> SessionCheckIn {
        if let dayId = record.planDayId,
           let existing = checkIns(on: record.date).first(where: { $0.planDayId == dayId }) {
            apply(record, to: existing)
            return existing
        }
        let row = SessionCheckIn(date: record.date, planDayId: record.planDayId, kind: record.kind,
                                 title: record.title, status: record.status)
        apply(record, to: row)
        context.insert(row)
        return row
    }

    func delete(_ checkIn: SessionCheckIn) {
        context.delete(checkIn)
    }

    func record(of row: SessionCheckIn) -> CheckInRecord {
        CheckInRecord(date: row.date, planDayId: row.planDayId, kind: row.kind, title: row.title, status: row.status,
                      effort: row.effort, soreness: row.soreness, note: row.note, healthWorkoutId: row.healthWorkoutId)
    }

    private func apply(_ record: CheckInRecord, to row: SessionCheckIn) {
        row.date = record.date
        row.kind = record.kind
        row.title = record.title
        row.status = record.status
        row.effort = record.effort.map { min(max($0, 1), 10) }
        row.soreness = record.soreness.map { min(max($0, 0), 3) }
        row.note = record.note
        row.healthWorkoutId = record.healthWorkoutId
    }
}
