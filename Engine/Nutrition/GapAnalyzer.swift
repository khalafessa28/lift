import Foundation

/// The four values a day is judged on, always in this order.
enum Nutrient: String, CaseIterable, Sendable, Hashable {
    case calories, protein, carbs, fat

    func value(_ m: Macros) -> Double {
        switch self {
        case .calories: m.kcal
        case .protein: m.protein
        case .carbs: m.carbs
        case .fat: m.fat
        }
    }
}

struct GapTolerance: Equatable, Sendable {
    /// The same band for every value: short below `1 − band` of its target, over above `1 + band`.
    var band: Double = 0.1
}

enum DayFlag: Hashable, Sendable {
    case short(Nutrient)
    case over(Nutrient)

    /// Calories, protein, carbs, fat — short before over for each.
    static let allCases: [DayFlag] = Nutrient.allCases.flatMap { [DayFlag.short($0), .over($0)] }
}

struct DayStatus: Equatable, Sendable {
    var eaten: Macros
    var target: Macros
    var flags: Set<DayFlag>

    var remaining: Macros { target - eaten }
}

/// One day's intake vs target — SPEC §11.1. No value counts more than another.
enum GapAnalyzer {
    static func status(eaten: Macros, target: Macros, tolerance: GapTolerance = GapTolerance()) -> DayStatus {
        var flags = Set<DayFlag>()
        for n in Nutrient.allCases {
            let goal = n.value(target)
            guard goal > 0 else { continue }
            let ratio = n.value(eaten) / goal
            if ratio < 1 - tolerance.band - 1e-9 { flags.insert(.short(n)) }
            if ratio > 1 + tolerance.band + 1e-9 { flags.insert(.over(n)) }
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
    /// Below target often; `average` is the mean shortfall on those days (g, or kcal for calories).
    case shortOften(Nutrient, days: Int, of: Int, average: Double)
    /// Above target often; `average` is the mean excess on those days.
    case overOften(Nutrient, days: Int, of: Int, average: Double)
    /// Calendar weekday numbers (1 = Sunday … 7 = Saturday) where the value runs high.
    case higherOn(Nutrient, weekdays: [Int])
    case onTrack(days: Int)
    case notEnoughData
}

struct PeriodSummary: Equatable, Sendable {
    var loggedDays: Int
    var average: Macros
    var averageGap: Macros
    var shortDays: [Nutrient: Int]
    var overDays: [Nutrient: Int]
    var higherWeekdays: [Nutrient: [Int]]
    var insights: [PeriodInsight]
}

/// Patterns over 7 / 30 days — SPEC §11.2. Calories, protein, carbs and fat are judged alike and
/// insights are ranked by how often they happen, not by which value they're about.
enum PeriodAnalyzer {
    static let minimumDays = 3
    /// An event is "often" when it happens on at least this share of logged days (and at least twice).
    static let oftenRatio = 0.3
    /// A weekday stands out when its average is this much above the period average (and above target).
    static let weekdayRatio = 1.2

    static func summarize(days: [DayRecord], target: Macros,
                          tolerance: GapTolerance = GapTolerance(),
                          calendar: Calendar = .current) -> PeriodSummary {
        let n = days.count
        let average = n > 0 ? days.map(\.eaten).sum() / Double(n) : .zero
        let statuses = days.map { GapAnalyzer.status(eaten: $0.eaten, target: target, tolerance: tolerance) }

        var shortDays: [Nutrient: [DayStatus]] = [:]
        var overDays: [Nutrient: [DayStatus]] = [:]
        var weekdays: [Nutrient: [Int]] = [:]
        for nutrient in Nutrient.allCases {
            shortDays[nutrient] = statuses.filter { $0.flags.contains(.short(nutrient)) }
            overDays[nutrient] = statuses.filter { $0.flags.contains(.over(nutrient)) }
            let high = higherWeekdays(nutrient, days: days, average: nutrient.value(average),
                                      target: nutrient.value(target), calendar: calendar)
            if !high.isEmpty { weekdays[nutrient] = high }
        }

        var summary = PeriodSummary(
            loggedDays: n, average: average, averageGap: average - target,
            shortDays: shortDays.mapValues(\.count).filter { $0.value > 0 },
            overDays: overDays.mapValues(\.count).filter { $0.value > 0 },
            higherWeekdays: weekdays, insights: [])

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

        // (days, order, insight): most frequent first; ties keep calories, protein, carbs, fat — short first.
        var ranked: [(Int, Int, PeriodInsight)] = []
        for (index, nutrient) in Nutrient.allCases.enumerated() {
            let goal = nutrient.value(target)
            if let short = shortDays[nutrient], often(short.count) {
                ranked.append((short.count, 2 * index, .shortOften(
                    nutrient, days: short.count, of: n, average: mean(short.map { goal - nutrient.value($0.eaten) }))))
            }
            if let over = overDays[nutrient], often(over.count) {
                ranked.append((over.count, 2 * index + 1, .overOften(
                    nutrient, days: over.count, of: n, average: mean(over.map { nutrient.value($0.eaten) - goal }))))
            }
        }
        var insights = ranked.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map(\.2)
        for nutrient in Nutrient.allCases {
            if let high = weekdays[nutrient] { insights.append(.higherOn(nutrient, weekdays: high)) }
        }
        summary.insights = insights.isEmpty ? [.onTrack(days: n)] : insights
        return summary
    }

    private static func higherWeekdays(_ nutrient: Nutrient, days: [DayRecord], average: Double, target: Double,
                                       calendar: Calendar) -> [Int] {
        guard average > 0 else { return [] }
        let byWeekday = Dictionary(grouping: days) { calendar.component(.weekday, from: $0.date) }
        return byWeekday.compactMap { weekday, records in
            guard records.count >= 2 else { return nil }
            let value = records.map { nutrient.value($0.eaten) }.reduce(0, +) / Double(records.count)
            return value >= average * weekdayRatio && value > target ? weekday : nil
        }
        .sorted()
    }
}
