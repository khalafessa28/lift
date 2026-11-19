import Foundation

struct WeighIn: Equatable, Sendable {
    var date: Date
    var kg: Double
}

/// Body-weight smoothing and trend — SPEC §10.1, §13.
enum WeightTrend {
    static let averageDays = 7
    static let slopeWindowDays = 28
    static let minWeighIns = 4
    static let minSpanDays = 14

    /// Average of the weigh-ins in the last 7 days, else the latest one.
    static func recentAverage(_ weighIns: [WeighIn], asOf now: Date, calendar: Calendar = .current) -> Double? {
        let past = weighIns.filter { $0.date <= now }
        guard let latest = past.max(by: { $0.date < $1.date }) else { return nil }
        let start = calendar.date(byAdding: .day, value: -(averageDays - 1), to: calendar.startOfDay(for: now)) ?? now
        let recent = past.filter { $0.date >= start }
        guard !recent.isEmpty else { return latest.kg }
        return recent.map(\.kg).reduce(0, +) / Double(recent.count)
    }

    /// Least-squares slope in kg per week over the last 28 days.
    /// `nil` unless there are ≥ 4 weigh-ins spanning ≥ 14 days.
    static func weeklySlope(_ weighIns: [WeighIn], asOf now: Date, calendar: Calendar = .current) -> Double? {
        Trend.weeklySlope(weighIns.map { ($0.date, $0.kg) }, asOf: now, windowDays: slopeWindowDays,
                          minPoints: minWeighIns, minSpanDays: minSpanDays, calendar: calendar)
    }
}

/// Least-squares trend of dated values.
enum Trend {
    /// Slope in units per week over the last `windowDays`; `nil` unless there are `minPoints` values
    /// spanning at least `minSpanDays`.
    static func weeklySlope(_ points: [(date: Date, value: Double)], asOf now: Date, windowDays: Int,
                            minPoints: Int, minSpanDays: Int, calendar: Calendar = .current) -> Double? {
        guard let start = calendar.date(byAdding: .day, value: -windowDays, to: now) else { return nil }
        let window = points.filter { $0.date >= start && $0.date <= now }
        guard window.count >= minPoints,
              let first = window.map(\.date).min(), let last = window.map(\.date).max(),
              last.timeIntervalSince(first) >= Double(minSpanDays) * 86_400 else { return nil }

        let xs = window.map { $0.date.timeIntervalSince(first) / 86_400 }   // days
        let ys = window.map(\.value)
        let n = Double(window.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for (x, y) in zip(xs, ys) {
            num += (x - meanX) * (y - meanY)
            den += (x - meanX) * (x - meanX)
        }
        guard den > 0 else { return nil }
        return num / den * 7
    }
}

/// Waist trend — SPEC §13 (phase 2). Waist is measured less often than weight, so the window is longer.
enum WaistTrend {
    static let windowDays = 56
    static let minMeasurements = 3
    static let minSpanDays = 14

    /// cm per week over the last 56 days; `nil` unless ≥ 3 measurements span ≥ 14 days.
    static func weeklySlope(_ measurements: [(date: Date, cm: Double)], asOf now: Date,
                            calendar: Calendar = .current) -> Double? {
        Trend.weeklySlope(measurements.map { ($0.date, $0.cm) }, asOf: now, windowDays: windowDays,
                          minPoints: minMeasurements, minSpanDays: minSpanDays, calendar: calendar)
    }
}

/// Expected results — SPEC §13.
enum Projection {
    static let kcalPerKg = 7700.0
    static let tdeeUncertainty = 0.10

    /// Expected weekly weight change in kg, as a range (TDEE ± 10 %).
    static func expectedWeeklyChange(averageIntakeKcal: Double, tdee: Double) -> ClosedRange<Double> {
        let low = (averageIntakeKcal - tdee * (1 + tdeeUncertainty)) * 7 / kcalPerKg
        let high = (averageIntakeKcal - tdee * (1 - tdeeUncertainty)) * 7 / kcalPerKg
        return min(low, high)...max(low, high)
    }
}
