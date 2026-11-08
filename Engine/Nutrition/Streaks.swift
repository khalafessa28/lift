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

/// What counts as "done" for a day — SPEC §12.
enum DayAchievement {
    static let proteinRatio = 0.9
    static let loggedRatio = 0.5

    static func proteinReached(eaten: Macros, target: Macros) -> Bool {
        target.protein > 0 && eaten.protein >= target.protein * proteinRatio
    }

    static func logged(eaten: Macros, target: Macros) -> Bool {
        target.kcal > 0 && eaten.kcal >= target.kcal * loggedRatio
    }

    static func stepsReached(steps: Int, goal: Int) -> Bool {
        goal > 0 && steps >= goal
    }
}
