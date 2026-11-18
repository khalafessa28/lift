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
                let row = PlanExercise(exerciseId: item.exerciseId, order: i, sets: item.sets, repsMin: item.repsMin,
                                       reps: item.reps, restSeconds: item.restSeconds, note: item.note)
                row.supersetGroup = item.supersetGroup
                return row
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
                  days: plan.sortedDays.map(draft(of:)))
    }

    /// A plan day as plain values.
    func draft(of day: PlanDay) -> PlanDraft.Day {
        .init(weekday: day.weekday, kind: day.kind, title: day.title, focusMuscles: day.focusMuscles,
              classId: day.classId, cardioMinutes: day.cardioMinutes,
              items: day.sortedItems.map {
                  .init(exerciseId: $0.exerciseId, sets: $0.sets, repsMin: $0.repsMin, reps: $0.reps,
                        restSeconds: $0.restSeconds, note: $0.note, supersetGroup: $0.supersetGroup)
              })
    }

    // MARK: Editing a plan (SPEC §4, 1B #3)

    /// Bounds for hand edits, so a slip of the finger cannot make an invalid plan.
    static let setsRange = 1...8
    static let repsRange = 1...30
    static let restRange = 30...300

    /// Sets, rep range and rest for one exercise, clamped; a reversed range is put in order.
    func update(_ item: PlanExercise, sets: Int, repsMin: Int, reps: Int, restSeconds: Int) {
        let low = Self.clamp(repsMin, Self.repsRange)
        let high = Self.clamp(reps, Self.repsRange)
        item.sets = Self.clamp(sets, Self.setsRange)
        item.repsMin = min(low, high)
        item.reps = max(low, high)
        item.restSeconds = Self.clamp(restSeconds, Self.restRange)
    }

    /// Adds an exercise at the end of a gym day.
    @discardableResult
    func add(_ exerciseId: String, to day: PlanDay, sets: Int, repsMin: Int, reps: Int, restSeconds: Int) -> PlanExercise {
        let item = PlanExercise(exerciseId: exerciseId, order: (day.sortedItems.last?.order ?? -1) + 1,
                                sets: 1, repsMin: 1, reps: 1, restSeconds: Self.restRange.lowerBound)
        update(item, sets: sets, repsMin: repsMin, reps: reps, restSeconds: restSeconds)
        context.insert(item)
        item.day = day
        if day.items == nil { day.items = [] }
        if !(day.items?.contains(item) ?? false) { day.items?.append(item) }
        return item
    }

    /// Pairs an exercise with the next one in the day as a superset, joining its group if it has one;
    /// on an exercise already in a superset, takes it out. A group left with one exercise dissolves.
    func toggleSuperset(_ item: PlanExercise) {
        guard let day = item.day else { return }
        let items = day.sortedItems
        if item.supersetGroup != nil {
            let group = item.supersetGroup
            item.supersetGroup = nil
            let left = items.filter { $0.supersetGroup == group }
            if left.count == 1 { left[0].supersetGroup = nil }
            return
        }
        guard let index = items.firstIndex(where: { $0 === item }), index + 1 < items.count else { return }
        let next = items[index + 1]
        let group = next.supersetGroup ?? ((items.compactMap(\.supersetGroup).max() ?? 0) + 1)
        item.supersetGroup = group
        next.supersetGroup = group
    }

    func remove(_ item: PlanExercise) {
        let day = item.day
        let group = item.supersetGroup
        day?.items?.removeAll { $0 === item }
        context.delete(item)
        if let day {
            renumber(day.sortedItems)
            let left = day.sortedItems.filter { group != nil && $0.supersetGroup == group }
            if left.count == 1 { left[0].supersetGroup = nil }
        }
    }

    /// Reorders a day's exercises like `List.onMove`.
    func moveItems(in day: PlanDay, from source: IndexSet, to destination: Int) {
        let items = day.sortedItems
        let moving = source.filter { $0 < items.count }.map { items[$0] }
        var kept = items.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let at = min(max(destination - source.filter { $0 < destination }.count, 0), kept.count)
        kept.insert(contentsOf: moving, at: at)
        renumber(kept)
    }

    /// Moves a training day to another weekday. Training days already there swap to the old weekday;
    /// rest rows on the target go, since an empty weekday already reads as rest.
    func move(_ day: PlanDay, to weekday: Int) {
        guard (1...7).contains(weekday), weekday != day.weekday, let plan = day.plan else { return }
        let from = day.weekday
        for other in plan.sortedDays where other.weekday == weekday {
            if other.kind == .rest {
                plan.days?.removeAll { $0 === other }
                context.delete(other)
            } else {
                other.weekday = from
            }
        }
        day.weekday = weekday
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func renumber(_ items: [PlanExercise]) {
        for (index, item) in items.enumerated() where item.order != index { item.order = index }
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
