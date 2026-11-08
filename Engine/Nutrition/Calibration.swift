import Foundation

struct CalibrationResult: Equatable, Sendable {
    /// Logged intake ÷ real need: < 1 means portions are logged smaller than they are.
    var factor: Double
    var adaptiveTDEE: Double
    var formulaTDEE: Double
    var completeDays: Int
    var weighIns: Int
}

enum CalibrationStatus: Equatable, Sendable {
    case calibrated(CalibrationResult)
    case needsData(weighInsNeeded: Int, completeDaysNeeded: Int)

    var factor: Double? {
        if case let .calibrated(r) = self { return r.factor }
        return nil
    }
}

/// Learns how the owner's approximate (portion-count) logging relates to real energy,
/// from logged intake and the weigh-in trend — SPEC §15.3.
///
/// adaptive TDEE = average logged intake − weekly weight change × 7,700 / 7.
/// factor = adaptive TDEE ÷ formula TDEE, clamped to 0.6–1.25.
enum Calibration {
    static let windowDays = 28
    static let minCompleteDays = 10
    static let factorRange: ClosedRange<Double> = 0.6...1.25

    /// - Parameters:
    ///   - completeDays: complete logged days (any range; only the last 28 days are used).
    ///   - weighIns: weigh-ins (only the last 28 days are used).
    static func status(completeDays: [DayRecord], weighIns: [WeighIn], formulaTDEE: Double,
                       asOf now: Date, calendar: Calendar = .current) -> CalibrationStatus {
        let start = calendar.date(byAdding: .day, value: -windowDays, to: now) ?? now
        let days = completeDays.filter { $0.date >= start && $0.date <= now }
        let window = weighIns.filter { $0.date >= start && $0.date <= now }

        guard let slope = WeightTrend.weeklySlope(window, asOf: now, calendar: calendar),
              days.count >= minCompleteDays, formulaTDEE > 0 else {
            return .needsData(weighInsNeeded: max(0, WeightTrend.minWeighIns - window.count),
                              completeDaysNeeded: max(0, minCompleteDays - days.count))
        }
        let intake = days.map(\.eaten.kcal).reduce(0, +) / Double(days.count)
        let adaptive = intake - slope * EnergyEngine.kcalPerKg / 7
        let raw = adaptive / formulaTDEE
        let factor = (min(max(raw, factorRange.lowerBound), factorRange.upperBound) * 100).rounded() / 100
        return .calibrated(CalibrationResult(factor: factor, adaptiveTDEE: adaptive.rounded(),
                                             formulaTDEE: formulaTDEE.rounded(),
                                             completeDays: days.count, weighIns: window.count))
    }
}
