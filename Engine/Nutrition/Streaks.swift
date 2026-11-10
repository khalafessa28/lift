import Foundation

/// Consecutive-day streaks — SPEC §12.
enum Streaks {
    /// Days in a row the goal was met, ending today. If today is not achieved (yet),
    /// the streak still counts up to yesterday — an unfinished day never breaks it.
    static func current(achievedDays: Set<Date>, today: Date, calendar: Calendar = .current) -> Int {
        let achieved = Set(achievedDays.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: today)
        if !achieved.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while achieved.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}

/// What counts as "done" for a day — SPEC §12b.
enum DayAchievement {
    /// A balanced day keeps every value within this share of its target (the ±10 % of `GapTolerance`).
    static let balancedBand = 0.1
    static let loggedRatio = 0.5

    /// Calories, protein, carbs and fat all within ±10 % of their targets; no value counts more than another.
    static func balanced(eaten: Macros, target: Macros) -> Bool {
        [(eaten.kcal, target.kcal), (eaten.protein, target.protein),
         (eaten.carbs, target.carbs), (eaten.fat, target.fat)]
            .allSatisfy { value, goal in goal > 0 && abs(value / goal - 1) <= balancedBand + 1e-9 }
    }

    static func logged(eaten: Macros, target: Macros) -> Bool {
        target.kcal > 0 && eaten.kcal >= target.kcal * loggedRatio
    }

    static func stepsReached(steps: Int, goal: Int) -> Bool {
        goal > 0 && steps >= goal
    }
}
