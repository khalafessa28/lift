import Foundation

/// Body-weight display unit. Weights are always stored in kg (SPEC §4, phase 1B #8).
enum WeightUnit: String, CaseIterable, Codable, Sendable {
    case kg, lb

    static let poundsPerKg = 2.204_622_621_8
    /// Plausible adult body weight; anything outside is treated as a typo.
    static let plausibleKg: ClosedRange<Double> = 30...300

    static func isPlausible(kg: Double?) -> Bool {
        guard let kg else { return false }
        return plausibleKg.contains(kg)
    }

    func fromKg(_ kg: Double) -> Double {
        self == .kg ? kg : kg * Self.poundsPerKg
    }

    func toKg(_ value: Double) -> Double {
        self == .kg ? value : value / Self.poundsPerKg
    }
}
