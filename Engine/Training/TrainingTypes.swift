import Foundation

/// Where the owner trains (SPEC §19.1). `home` = dumbbells and bodyweight, no machines or bench.
enum TrainingModality: String, Codable, Sendable, CaseIterable {
    case gym, home, classes, mixed
}

/// What the training is for (SPEC §19.1). Defaults to the nutrition goal.
enum TrainingGoal: String, Codable, Sendable, CaseIterable {
    case recomposition, fatLoss, muscleGain, fitness
}

enum TrainingExperience: String, Codable, Sendable, CaseIterable {
    case new, some, experienced
}

/// What a day of the plan holds (SPEC §19.2).
enum PlanDayKind: String, Codable, Sendable, CaseIterable {
    case gym, `class`, cardio, rest
}

/// Where a plan came from.
enum PlanSource: String, Codable, Sendable {
    case ai, template, manual
}

/// How a planned session went (SPEC §19.4).
enum CheckInStatus: String, Codable, Sendable, CaseIterable {
    case done, partial, missed
}

/// Weekdays as `Calendar` numbers (1 = Sunday … 7 = Saturday), stored as "1,3,5".
enum WeekdayList {
    static func decode(_ raw: String) -> [Int] {
        raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .filter { (1...7).contains($0) }
    }

    static func encode(_ days: [Int]) -> String {
        Array(Set(days.filter { (1...7).contains($0) })).sorted().map(String.init).joined(separator: ",")
    }
}

/// A comma-separated list of tokens (muscles, equipment).
enum TokenList {
    static func decode(_ raw: String) -> [String] {
        raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func encode(_ tokens: [String]) -> String {
        tokens.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ",")
    }
}
