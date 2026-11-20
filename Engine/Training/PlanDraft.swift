import Foundation

/// A plan as plain values: what the templates and the AI produce, what the validator checks and
/// what export writes (SPEC §19.2). The repository turns it into SwiftData rows.
struct PlanDraft: Codable, Equatable, Sendable {
    var name: String
    var source: PlanSource
    var rationale: String = ""
    var aiModel: String?
    var days: [Day]

    struct Day: Codable, Equatable, Sendable {
        /// `Calendar` weekday, 1 = Sunday … 7 = Saturday.
        var weekday: Int
        var kind: PlanDayKind
        var title: String = ""
        var focusMuscles: [String] = []
        var classId: String?
        var cardioMinutes: Int?
        var items: [Item] = []
    }

    struct Item: Codable, Equatable, Sendable {
        var exerciseId: String
        var sets: Int
        var repsMin: Int
        var reps: Int
        var restSeconds: Int
        var note: String = ""
        /// Exercises sharing a number are done as a superset (SPEC §3).
        var supersetGroup: Int?
    }

    /// Days that are not rest.
    var trainingDays: [Day] { days.filter { $0.kind != .rest } }
}

/// A check-in as plain values, for the adherence and recovery rules (SPEC §19.4).
struct CheckInRecord: Codable, Equatable, Sendable {
    var date: Date
    var planDayId: String?
    var kind: PlanDayKind
    var title: String
    var status: CheckInStatus
    var effort: Int?
    var soreness: Int?
    var note: String = ""
    var healthWorkoutId: String?
}
