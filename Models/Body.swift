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
