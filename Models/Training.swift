import Foundation
import SwiftData

/// How and how often the owner trains — one row (SPEC §19.1).
@Model
final class TrainingProfile {
    var daysPerWeek: Int = 3
    /// Preferred weekdays as `Calendar` numbers, "1,3,5"; empty = no preference.
    var preferredWeekdaysRaw: String = ""
    var modalityRaw: String = TrainingModality.gym.rawValue
    var experienceRaw: String = TrainingExperience.new.rawValue
    var sessionMinutes: Int = 60
    /// Free text, e.g. "lower back".
    var limitations: String = ""
    /// The coach may send the training summary to the AI (SPEC §19.3).
    var coachAIEnabled: Bool = false
    /// `TrainingGoal` raw value; empty until the intake form is filled.
    var goalRaw: String = ""
    /// When the owner filled the intake form. Until then the values above are defaults, not answers,
    /// and the coach must ask before proposing a plan.
    var intakeAt: Date?
    var createdAt: Date = Date.now
    /// Bar used by the plate calculator, kg (SPEC §7).
    var barWeightKg: Double = 20
    /// Plates per side, "25x4,20x4,…"; empty = the standard set.
    var platesRaw: String = ""
    /// Show the RIR column while logging (SPEC phase 2 #8).
    var showRIR: Bool = false

    init() {}

    var preferredWeekdays: [Int] {
        get { WeekdayList.decode(preferredWeekdaysRaw) }
        set { preferredWeekdaysRaw = WeekdayList.encode(newValue) }
    }

    var modality: TrainingModality {
        get { TrainingModality(rawValue: modalityRaw) ?? .gym }
        set { modalityRaw = newValue.rawValue }
    }

    var experience: TrainingExperience {
        get { TrainingExperience(rawValue: experienceRaw) ?? .new }
        set { experienceRaw = newValue.rawValue }
    }

    var goal: TrainingGoal? {
        get { TrainingGoal(rawValue: goalRaw) }
        set { goalRaw = newValue?.rawValue ?? "" }
    }

    var intakeDone: Bool { intakeAt != nil }

    var plates: [PlateStock] {
        get { PlateStock.decode(platesRaw) }
        set { platesRaw = PlateStock.encode(newValue) }
    }
}

/// A weekly training plan (SPEC §19.2). One is active at a time.
@Model
final class TrainingPlan {
    var planId: String = UUID().uuidString
    var name: String = ""
    var createdAt: Date = Date.now
    var isActive: Bool = false
    var sourceRaw: String = PlanSource.manual.rawValue
    /// Why this split, shown under the plan.
    var rationale: String = ""
    /// The AI model that proposed it, when it came from the AI.
    var aiModelRaw: String?
    @Relationship(deleteRule: .cascade, inverse: \PlanDay.plan)
    var days: [PlanDay]? = []

    init(name: String, source: PlanSource, rationale: String = "") {
        self.name = name
        self.sourceRaw = source.rawValue
        self.rationale = rationale
    }

    var source: PlanSource {
        get { PlanSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var sortedDays: [PlanDay] {
        (days ?? []).sorted { ($0.weekday, $0.order) < ($1.weekday, $1.order) }
    }
}

/// One day of a plan: gym, a class, cardio or rest.
@Model
final class PlanDay {
    var dayId: String = UUID().uuidString
    /// `Calendar` weekday, 1 = Sunday … 7 = Saturday.
    var weekday: Int = 1
    var order: Int = 0
    var kindRaw: String = PlanDayKind.rest.rawValue
    var title: String = ""
    /// Major muscles this day trains hard, "chest,shoulders".
    var focusMusclesRaw: String = ""
    /// Class type from the catalogue when `kind == .class`.
    var classId: String?
    var cardioMinutes: Int?
    var plan: TrainingPlan?
    @Relationship(deleteRule: .cascade, inverse: \PlanExercise.day)
    var items: [PlanExercise]? = []

    init(weekday: Int, kind: PlanDayKind, title: String = "", order: Int = 0) {
        self.weekday = weekday
        self.kindRaw = kind.rawValue
        self.title = title
        self.order = order
    }

    var kind: PlanDayKind {
        get { PlanDayKind(rawValue: kindRaw) ?? .rest }
        set { kindRaw = newValue.rawValue }
    }

    var focusMuscles: [String] {
        get { TokenList.decode(focusMusclesRaw) }
        set { focusMusclesRaw = TokenList.encode(newValue) }
    }

    var sortedItems: [PlanExercise] {
        (items ?? []).sorted { $0.order < $1.order }
    }
}

/// An exercise on a gym day, with its sets, rep range and rest.
@Model
final class PlanExercise {
    var exerciseId: String = ""
    var order: Int = 0
    var sets: Int = 3
    var repsMin: Int = 8
    var reps: Int = 12
    var restSeconds: Int = 90
    var note: String = ""
    /// Exercises of a day sharing a number are a superset.
    var supersetGroup: Int?
    var day: PlanDay?

    init(exerciseId: String, order: Int, sets: Int, repsMin: Int, reps: Int, restSeconds: Int, note: String = "") {
        self.exerciseId = exerciseId
        self.order = order
        self.sets = sets
        self.repsMin = repsMin
        self.reps = reps
        self.restSeconds = restSeconds
        self.note = note
    }

    /// The plain values the session rules use.
    var planned: PlannedExercise {
        PlannedExercise(exerciseId: exerciseId, sets: sets, repsMin: repsMin, reps: reps, restSeconds: restSeconds,
                        supersetGroup: supersetGroup)
    }
}

/// How a session went (SPEC §19.4). Kept as a log: changing the plan later never rewrites it.
@Model
final class SessionCheckIn {
    var date: Date = Date.now
    /// The plan day it belongs to, if any (`PlanDay.dayId`).
    var planDayId: String?
    /// Snapshot of the day's kind and title at check-in time.
    var kindRaw: String = PlanDayKind.gym.rawValue
    var title: String = ""
    var statusRaw: String = CheckInStatus.done.rawValue
    /// 1–10.
    var effort: Int?
    /// 0–3.
    var soreness: Int?
    var note: String = ""
    /// The Health workout it was linked to.
    var healthWorkoutId: String?

    init(date: Date, planDayId: String?, kind: PlanDayKind, title: String, status: CheckInStatus) {
        self.date = date
        self.planDayId = planDayId
        self.kindRaw = kind.rawValue
        self.title = title
        self.statusRaw = status.rawValue
    }

    var kind: PlanDayKind {
        get { PlanDayKind(rawValue: kindRaw) ?? .gym }
        set { kindRaw = newValue.rawValue }
    }

    var status: CheckInStatus {
        get { CheckInStatus(rawValue: statusRaw) ?? .done }
        set { statusRaw = newValue.rawValue }
    }
}
