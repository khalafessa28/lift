import Foundation

/// One day of the activity heatmap (SPEC phase 2 #5).
struct ActivityDay: Equatable, Sendable {
    enum Level: Int, Sendable, Comparable {
        case none = 0
        /// Checked in (done or partly done) without a logged workout: a class, cardio, a quick check-in.
        case checkedIn = 1
        /// A logged gym workout.
        case logged = 2

        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    var date: Date
    var level: Level
    /// After `endingOn`: drawn empty.
    var isFuture: Bool
}

/// Hard sets in one calendar week.
struct WeeklySets: Equatable, Sendable {
    var weekStart: Date
    var sets: Int
}

enum ProgressCharts {
    /// A grid of weeks (columns, oldest first), each with 7 days starting on the calendar's first weekday,
    /// ending with the week that holds `endingOn`. `levels` maps start-of-day dates to what happened.
    static func activity(levels: [Date: ActivityDay.Level], endingOn: Date, weeks: Int = 53,
                         calendar: Calendar) -> [[ActivityDay]] {
        let today = calendar.startOfDay(for: endingOn)
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let first = calendar.date(byAdding: .weekOfYear, value: -(max(weeks, 1) - 1), to: thisWeek) else { return [] }
        return (0..<max(weeks, 1)).map { w in
            (0..<7).compactMap { d in
                guard let date = calendar.date(byAdding: .day, value: w * 7 + d, to: first) else { return nil }
                let day = calendar.startOfDay(for: date)
                return ActivityDay(date: day, level: day > today ? .none : levels[day] ?? .none, isFuture: day > today)
            }
        }
    }

    /// The highest level per day from check-ins and logged workouts.
    static func levels(checkIns: [CheckInRecord], workouts: [Date], calendar: Calendar) -> [Date: ActivityDay.Level] {
        var result: [Date: ActivityDay.Level] = [:]
        for c in checkIns where c.status != .missed {
            let day = calendar.startOfDay(for: c.date)
            result[day] = max(result[day] ?? .none, .checkedIn)
        }
        for w in workouts {
            result[calendar.startOfDay(for: w)] = .logged
        }
        return result
    }

    /// Done hard sets (not warm-ups) per calendar week for the last `weeks` weeks, oldest first, empty
    /// weeks included.
    static func weeklySets(_ workouts: [LoggedWorkout], weeks: Int = 8, endingOn: Date,
                           calendar: Calendar) -> [WeeklySets] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: endingOn)?.start else { return [] }
        var counts: [Date: Int] = [:]
        for w in workouts {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: w.startedAt)?.start else { continue }
            counts[start, default: 0] += WorkoutLog.doneHardSets(w)
        }
        return (0..<max(weeks, 1)).reversed().compactMap { back in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) else { return nil }
            return WeeklySets(weekStart: start, sets: counts[start] ?? 0)
        }
    }

    /// The planned path from the start weight to the target at `weeklyRateKg` a week (either direction),
    /// as two points: the start, and where it reaches the target or `until`, whichever comes first.
    static func goalPath(start: Date, startKg: Double, targetKg: Double, weeklyRateKg: Double,
                         until: Date) -> [(date: Date, kg: Double)] {
        guard weeklyRateKg > 0, until > start else { return [] }
        let gap = targetKg - startKg
        let weeksToTarget = abs(gap) / weeklyRateKg
        let reach = start.addingTimeInterval(weeksToTarget * 7 * 86_400)
        let end = min(reach, until)
        let weeks = end.timeIntervalSince(start) / (7 * 86_400)
        let kg = startKg + (gap < 0 ? -1 : 1) * min(weeks * weeklyRateKg, abs(gap))
        return [(start, startKg), (end, kg)]
    }
}
