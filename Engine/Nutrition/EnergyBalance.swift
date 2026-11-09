import Foundation

/// One complete logged day for the energy balance (incomplete days are never passed in).
struct BalanceDay: Equatable, Sendable {
    var date: Date
    var intake: Double
    /// Estimated burn that day, in the same (calibrated) units as intake.
    var burn: Double

    var delta: Double { burn - intake }
}

struct WeekBalance: Equatable, Sendable {
    var weekStart: Date
    /// Planned burn − intake for the whole week (positive = deficit, negative = surplus).
    var planned: Double
    /// Burn − intake over the complete days counted so far.
    var actual: Double
    var countedDays: Int
    /// Days of the week not counted yet (today included unless it is already complete).
    var remainingDays: Int

    /// What each remaining day needs to average to finish the week on plan.
    var perDayToStayOnPlan: Double? {
        remainingDays > 0 ? (planned - actual) / Double(remainingDays) : nil
    }

    /// Average burn − intake per counted day.
    var averageDaily: Double? { countedDays > 0 ? actual / Double(countedDays) : nil }

    /// Share of the planned deficit (or surplus) reached, 0…1+.
    var progress: Double {
        planned != 0 ? actual / planned : 0
    }
}

struct CumulativeBalance: Equatable, Sendable {
    var since: Date
    /// Σ(burn − intake) in calibrated units (positive = deficit).
    var delta: Double
    var countedDays: Int
    /// Body-weight change this corresponds to, in real kg (negative = loss).
    var expectedKgChange: Double

    /// Average burn − intake per counted day.
    var averageDaily: Double? { countedDays > 0 ? delta / Double(countedDays) : nil }
}

/// Is the owner keeping to the plan over a week or a month? Single days don't matter — only the
/// average over the days that were logged completely (SPEC §15.2).
enum AdherenceVerdict: Equatable, Sendable {
    case onPlan, close, offPlan
    /// Well past the planned deficit (or surplus) — too fast for keeping muscle.
    case beyondPlan
    case notEnoughDays
}

enum Adherence {
    static let minimumWeekDays = 3
    static let minimumMonthDays = 10
    /// For maintenance, an average daily balance within this is on plan (and twice this is close).
    static let maintenanceTolerance = 150.0

    static func verdict(averageDaily: Double?, plannedDailyDeficit: Double, countedDays: Int,
                        minimumDays: Int = minimumWeekDays) -> AdherenceVerdict {
        guard let averageDaily, countedDays >= minimumDays else { return .notEnoughDays }
        if abs(plannedDailyDeficit) <= 1 {
            let off = abs(averageDaily)
            if off <= maintenanceTolerance { return .onPlan }
            return off <= 2 * maintenanceTolerance ? .close : .offPlan
        }
        let share = averageDaily / plannedDailyDeficit
        switch share {
        case 1.5...: return .beyondPlan
        case 0.8...: return .onPlan
        case 0.5...: return .close
        default: return .offPlan
        }
    }
}

/// The cumulative deficit / surplus — SPEC §15.2.
enum EnergyBalance {
    static let kcalPerStepPerKg = CompensationAdvisor.kcalPerStepPerKg

    /// Daily burn, best source first (SPEC §15.2):
    /// 1. active energy from Health (Apple Watch, workouts from apps like GymNation): BMR × 1.1 + active;
    /// 2. steps: BMR × 1.2 + walking;
    /// 3. the activity-based TDEE.
    /// Multiplied by the calibration factor so it is in the same units as logged intake.
    static func burn(bmr: Double, tdee: Double, weightKg: Double, steps: Int?, activeEnergy: Double? = nil,
                     calibration: Double = 1) -> Double {
        let base: Double
        if let activeEnergy, activeEnergy > 0 {
            base = bmr * 1.1 + activeEnergy
        } else if let steps, steps > 0 {
            base = bmr * 1.2 + Double(steps) * kcalPerStepPerKg * weightKg
        } else {
            base = tdee
        }
        return base * calibration
    }

    static func week(days: [BalanceDay], plannedDailyDeficit: Double, today: Date,
                     calendar: Calendar = .current) -> WeekBalance {
        let interval = calendar.dateInterval(of: .weekOfYear, for: today)
            ?? DateInterval(start: calendar.startOfDay(for: today), duration: 7 * 86_400)
        let start = interval.start
        let inWeek = days.filter { $0.date >= start && $0.date < interval.end }
        let todayStart = calendar.startOfDay(for: today)
        let daysSoFar = (calendar.dateComponents([.day], from: start, to: todayStart).day ?? 0) + 1
        let todayCounted = inWeek.contains { calendar.isDate($0.date, inSameDayAs: today) }
        let remaining = max(0, 7 - daysSoFar + (todayCounted ? 0 : 1))
        return WeekBalance(weekStart: start, planned: plannedDailyDeficit * 7,
                           actual: inWeek.map(\.delta).reduce(0, +),
                           countedDays: inWeek.count, remainingDays: remaining)
    }

    /// The last `count` calendar weeks, oldest first (the current week last) — SPEC §15.2.
    static func weeks(days: [BalanceDay], plannedDailyDeficit: Double, count: Int, today: Date,
                      calendar: Calendar = .current) -> [WeekBalance] {
        (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -7 * back, to: today) else { return nil }
            return week(days: days, plannedDailyDeficit: plannedDailyDeficit, today: day, calendar: calendar)
        }
    }

    /// Adherence over counted days: average actual daily deficit ÷ planned daily deficit.
    /// 1 = exactly on plan; nil when nothing is counted or the plan is maintenance.
    static func adherence(_ week: WeekBalance, plannedDailyDeficit: Double) -> Double? {
        guard let avg = week.averageDaily, abs(plannedDailyDeficit) > 1 else { return nil }
        return avg / plannedDailyDeficit
    }

    static func cumulative(days: [BalanceDay], since: Date, calibration: Double = 1) -> CumulativeBalance {
        let counted = days.filter { $0.date >= since }
        let delta = counted.map(\.delta).reduce(0, +)
        let kg = -delta / (EnergyEngine.kcalPerKg * max(calibration, 0.01))
        return CumulativeBalance(since: since, delta: delta, countedDays: counted.count,
                                 expectedKgChange: (kg * 100).rounded() / 100)
    }
}

/// When a target weight is reached at the planned pace — SPEC §15.1.
enum GoalPlan {
    /// Weeks to go from `current` to `target` at `weeklyChangeKg` (signed); nil if the pace
    /// is zero or heads the wrong way.
    static func weeksToTarget(currentKg: Double, targetKg: Double?, weeklyChangeKg: Double) -> Double? {
        guard let targetKg, abs(weeklyChangeKg) > 0.01 else { return nil }
        let weeks = (targetKg - currentKg) / weeklyChangeKg
        return weeks > 0 ? weeks : nil
    }

    static func targetDate(currentKg: Double, targetKg: Double?, weeklyChangeKg: Double, from now: Date,
                           calendar: Calendar = .current) -> Date? {
        guard let weeks = weeksToTarget(currentKg: currentKg, targetKg: targetKg, weeklyChangeKg: weeklyChangeKg)
        else { return nil }
        return calendar.date(byAdding: .day, value: Int((weeks * 7).rounded(.up)), to: now)
    }
}
