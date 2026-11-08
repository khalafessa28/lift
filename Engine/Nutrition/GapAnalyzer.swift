import Foundation

struct GapTolerance: Equatable, Sendable {
    /// Protein below this share of the target counts as short.
    var proteinShortRatio: Double = 0.9
    /// Fat or carbs above this share of the target count as over.
    var overRatio: Double = 1.1
    /// Calories above target by more than this count as over.
    var calorieSlackKcal: Double = 100
}

enum DayFlag: String, CaseIterable, Sendable {
    case proteinShort, fatOver, carbsOver, calorieOver
}

struct DayStatus: Equatable, Sendable {
    var eaten: Macros
    var target: Macros
    var flags: Set<DayFlag>

    var remaining: Macros { target - eaten }
}

/// One day's intake vs target — SPEC §11.1.
enum GapAnalyzer {
    static func status(eaten: Macros, target: Macros, tolerance: GapTolerance = GapTolerance()) -> DayStatus {
        var flags = Set<DayFlag>()
        if target.protein > 0, eaten.protein < target.protein * tolerance.proteinShortRatio {
            flags.insert(.proteinShort)
        }
        if target.fat > 0, eaten.fat > target.fat * tolerance.overRatio {
            flags.insert(.fatOver)
        }
        if target.carbs > 0, eaten.carbs > target.carbs * tolerance.overRatio {
            flags.insert(.carbsOver)
        }
        if eaten.kcal > target.kcal + tolerance.calorieSlackKcal {
            flags.insert(.calorieOver)
        }
        return DayStatus(eaten: eaten, target: target, flags: flags)
    }
}

/// A day that has something logged.
struct DayRecord: Equatable, Sendable {
    var date: Date
    var eaten: Macros
}

enum PeriodInsight: Equatable, Sendable {
    case proteinShortOften(days: Int, of: Int, averageGapGrams: Double)
    case fatOverOften(days: Int, of: Int, averageExcessGrams: Double)
    case calorieOverOften(days: Int, of: Int, averageExcessKcal: Double)
    /// Calendar weekday numbers (1 = Sunday … 7 = Saturday).
    case fatHigherOn(weekdays: [Int])
    case onTrack(days: Int)
    case notEnoughData
}

struct PeriodSummary: Equatable, Sendable {
    var loggedDays: Int
    var average: Macros
    var averageGap: Macros
    var proteinShortDays: Int
    var fatOverDays: Int
    var calorieOverDays: Int
    var highFatWeekdays: [Int]
    var insights: [PeriodInsight]
}

/// Patterns over 7 / 30 days — SPEC §11.2.
enum PeriodAnalyzer {
    static let minimumDays = 3
    /// An event is "often" when it happens on at least this share of logged days (and at least twice).
    static let oftenRatio = 0.3
    /// A weekday stands out when its average fat is this much above the period average.
    static let weekdayFatRatio = 1.2

    static func summarize(days: [DayRecord], target: Macros,
                          tolerance: GapTolerance = GapTolerance(),
                          calendar: Calendar = .current) -> PeriodSummary {
        let n = days.count
        let average = n > 0 ? days.map(\.eaten).sum() / Double(n) : .zero
        let statuses = days.map { GapAnalyzer.status(eaten: $0.eaten, target: target, tolerance: tolerance) }

        let shortDays = statuses.filter { $0.flags.contains(.proteinShort) }
        let fatDays = statuses.filter { $0.flags.contains(.fatOver) }
        let kcalDays = statuses.filter { $0.flags.contains(.calorieOver) }
        let weekdays = highFatWeekdays(days: days, overallAverageFat: average.fat, targetFat: target.fat, calendar: calendar)

        var summary = PeriodSummary(
            loggedDays: n, average: average, averageGap: average - target,
            proteinShortDays: shortDays.count, fatOverDays: fatDays.count, calorieOverDays: kcalDays.count,
            highFatWeekdays: weekdays, insights: [])

        guard n >= minimumDays else {
            summary.insights = [.notEnoughData]
            return summary
        }

        func often(_ count: Int) -> Bool {
            count >= 2 && Double(count) >= oftenRatio * Double(n)
        }
        func mean(_ values: [Double]) -> Double {
            values.isEmpty ? 0 : (values.reduce(0, +) / Double(values.count) * 10).rounded() / 10
        }

        var insights: [PeriodInsight] = []
        if often(shortDays.count) {
            insights.append(.proteinShortOften(days: shortDays.count, of: n,
                                               averageGapGrams: mean(shortDays.map { target.protein - $0.eaten.protein })))
        }
        if often(fatDays.count) {
            insights.append(.fatOverOften(days: fatDays.count, of: n,
                                          averageExcessGrams: mean(fatDays.map { $0.eaten.fat - target.fat })))
        }
        if often(kcalDays.count) {
            insights.append(.calorieOverOften(days: kcalDays.count, of: n,
                                              averageExcessKcal: mean(kcalDays.map { $0.eaten.kcal - target.kcal })))
        }
        if !weekdays.isEmpty {
            insights.append(.fatHigherOn(weekdays: weekdays))
        }
        summary.insights = insights.isEmpty ? [.onTrack(days: n)] : insights
        return summary
    }

    private static func highFatWeekdays(days: [DayRecord], overallAverageFat: Double, targetFat: Double,
                                        calendar: Calendar) -> [Int] {
        guard overallAverageFat > 0 else { return [] }
        let byWeekday = Dictionary(grouping: days) { calendar.component(.weekday, from: $0.date) }
        return byWeekday.compactMap { weekday, records in
            guard records.count >= 2 else { return nil }
            let fat = records.map(\.eaten.fat).reduce(0, +) / Double(records.count)
            return fat >= overallAverageFat * weekdayFatRatio && fat > targetFat ? weekday : nil
        }
        .sorted()
    }
}
