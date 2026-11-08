import Foundation
import SwiftData

enum MeasurementSource: String, Codable, Sendable {
    case manual, health
}

/// A weigh-in, always in kg (SPEC §3).
@Model
final class BodyWeight {
    var date: Date = Date.now
    var kg: Double = 0
    var sourceRaw: String = MeasurementSource.manual.rawValue
    /// HealthKit sample UUID, so imports are never duplicated.
    var healthSampleId: String?

    init(date: Date = .now, kg: Double, source: MeasurementSource = .manual, healthSampleId: String? = nil) {
        self.date = date
        self.kg = kg
        self.sourceRaw = source.rawValue
        self.healthSampleId = healthSampleId
    }

    var source: MeasurementSource {
        get { MeasurementSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }
}

/// Waist circumference — the better recomposition signal (SPEC §13).
@Model
final class BodyMeasurement {
    var date: Date = Date.now
    var waistCm: Double = 0

    init(date: Date = .now, waistCm: Double) {
        self.date = date
        self.waistCm = waistCm
    }
}

/// The owner's own answer to "is today's log complete?" — overrides the automatic rule (SPEC §15.2).
@Model
final class DayCompletion {
    var day: Date = Date.now
    var complete: Bool = true

    init(day: Date, complete: Bool) {
        self.day = day
        self.complete = complete
    }
}
